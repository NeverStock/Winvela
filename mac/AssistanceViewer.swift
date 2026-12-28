import SwiftUI

// Independent from Canvas, saved profiles, RDP hotkeys and clipboard.
// The main thread queues events, only the worker writes to the transport.
private final class ViewerWorker:@unchecked Sendable {
    private let context:UnsafeMutableRawPointer
    private var lastFrame=0.0
    private var image:CGImage?

    init(_ context:UnsafeMutableRawPointer) {self.context=context}
    func cancel(){vk_view_cancel(context)}
    func current(_ stamp:UInt64)->Bool {vk_view_control(context)==stamp}
    func request(_ stamp:UInt64){_ = vk_view_request(context,stamp)}
    func end(){vk_view_end(context)}
    func enqueue(_ grant:UInt64,_ kind:UInt32,_ code:UInt32,_ x:UInt32,_ y:UInt32)->Bool{
        vk_view_input(context,grant,kind,code,x,y)
    }

    func run(_ deliver:@escaping @MainActor (Int32,CGImage?,UInt32,UInt64)->Void) {
        var previous:Int32 = -100
        var previousControl=UInt64.max
        while true {
            let status=autoreleasepool {
                vk_view_step(context,Unmanaged.passUnretained(self).toOpaque()){ opaque,bytes,w,h,stride in
                    guard let opaque,let bytes else {return 0}
                    let worker=Unmanaged<ViewerWorker>.fromOpaque(opaque).takeUnretainedValue()
                    let now=ProcessInfo.processInfo.systemUptime
                    guard now-worker.lastFrame>=1.0/30 else {return 0}
                    let buffer=Data(bytes:bytes,count:Int(stride)*Int(h))
                    guard let provider=CGDataProvider(data:buffer as CFData),
                          let frame=CGImage(width:Int(w),height:Int(h),bitsPerComponent:8,bitsPerPixel:32,
                              bytesPerRow:Int(stride),space:CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),
                              provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
                    else {return 0}
                    worker.lastFrame=now
                    worker.image=frame
                    return 1
                }
            }
            if status != previous || image != nil || previousControl != vk_view_control(context) {
                // Back pressure bounds the frame queue. Recheck permissions on
                // delivery because a channel thread can revoke while we wait.
                DispatchQueue.main.sync {
                    let current=status<0 ? status : vk_view_state(context)
                    previousControl=vk_view_control(context)
                    deliver(current,current==WV_RA_WATCHING ? image:nil,vk_view_result(context),previousControl)
                }
                previous=status
                image=nil
            }
            if status<0 {break}
        }
        vk_view_free(context)
    }
}

@MainActor
final class AssistanceViewer:NSObject,ObservableObject,NSWindowDelegate {
    let id=UUID()
    let address:String
    private var worker:ViewerWorker?
    private(set) var window:NSWindow?
    @Published private(set) var image:CGImage?
    @Published private(set) var status=Int32(WV_RA_CONNECTING)
    @Published private(set) var stamp=UInt64(WV_RC_UNAVAILABLE)
    var controlCurrent:Bool {phase==WV_RC_ACTIVE && worker?.current(stamp)==true}
    var phase:Int {Int(stamp & 255)}
    weak var input:AssistanceInput?
    var controlTitle:String {
        switch phase {
        case WV_RC_QUEUED,WV_RC_PENDING:return L("raPending")
        case WV_RC_ACTIVE:return L("raActive")
        case WV_RC_REFUSED:return L("raRefused")
        case WV_RC_REVOKED:return L("raRevoked")
        case WV_RC_TIMEOUT:return L("raTimeout")
        default:return L("raReadOnly")
        }
    }
    var canRequest:Bool {
        image != nil && [WV_RC_VIEW,WV_RC_REFUSED,WV_RC_REVOKED].contains(phase)
    }
    func requestControl(){if canRequest {worker?.request(stamp)}}
    func endControl(){
        input?.releaseHeld()
        worker?.end()
    }
    @discardableResult func send(_ grant:UInt64,_ kind:UInt32,_ code:UInt32,_ x:UInt32,_ y:UInt32)->Bool {
        guard grant==stamp,phase==WV_RC_ACTIVE,status==WV_RA_WATCHING,image != nil else {return false}
        return worker?.enqueue(grant,kind,code,x,y)==true
    }
    func windowDidResignKey(_ notification:Notification){input?.releaseHeld()}
    var finished:Bool {status<0}
    private var resultCode:UInt32=0
    var message:String {
        let code=resultCode==0 ? "" : String(format:" (MS-RA 0x%08X)",resultCode)
        switch Int(status) {
        case WV_RA_CONNECTING:return L("connecting")
        case WV_RA_WAITING:return L("raWaiting")
        case WV_RA_WATCHING:return L("waiting")
        case WV_RA_KEY:return L("error.raKey")
        case WV_RA_PASSWORD:return L("error.raVerification")+code
        case WV_RA_DENIED:return L("error.raDenied")+code
        case WV_RA_EXPIRED:return L("error.raExpired")
        case WV_RA_CLOSED:return L("error.closed")
        default:return L("error.connect")
        }
    }
    init(_ invitation:AssistanceInvitation,_ details:AssistanceInvitation.Details,
         _ endpoint:AssistanceInvitation.Endpoint,_ password:String) throws {
        guard details.supportsViewing,details.endpoints.contains(endpoint) else {
            throw AssistanceInvitation.Failure.unsupported
        }
        try invitation.checkTime()
        vk_init()
        guard let context=vk_view_new(endpoint.host,endpoint.port,endpoint.transportSessionID.map(Int64.init) ?? -1,
                                      details.sessionID,invitation.passStub,
                                      password,details.fingerprint,Int64(invitation.end.timeIntervalSince1970))
        else {throw CocoaError(.fileReadUnknown)}
        address=endpoint.address
        worker=ViewerWorker(context)
        super.init()
    }
    func show(in app:Application) {
        guard let worker else {return}
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:600),
                            styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        self.window=window
        window.isReleasedWhenClosed=false
        window.title=L("raTitle")
        window.subtitle=address
        window.acceptsMouseMovedEvents=true
        window.delegate=self
        window.contentView=NSHostingView(rootView:AssistanceScreen(viewer:self))
        window.contentMinSize=NSSize(width:440,height:260)
        window.center()
        app.front(window)
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            worker.run { [weak self] status,frame,result,stamp in
                guard let self,self.worker != nil else {return}
                if status<0 {self.worker=nil}
                if self.stamp != stamp {self.stamp=stamp}
                self.resultCode=result
                self.status=status
                if status != WV_RA_WATCHING {self.image=nil}
                else if let frame {self.image=frame}
            }
        }
    }
    func stop(){
        worker?.cancel()
        worker=nil
        image=nil
    }
    func close(){window?.close()}
    func windowWillClose(_ notification:Notification) {
        stop()
        window=nil
        (NSApp.delegate as? Application)?.viewers.removeValue(forKey:id)
    }
}

extension Application {
    func showViewer(_ viewer:AssistanceViewer) {
        viewers[viewer.id]=viewer
        viewer.show(in:self)
    }
}

private struct AssistanceScreen:View {
    @ObservedObject var viewer:AssistanceViewer
    var body:some View {
        ZStack {
            if let image=viewer.image {
                VStack(spacing:0) {
                    HStack(spacing:10) {
                        let active=viewer.phase==WV_RC_ACTIVE
                        if viewer.phase==WV_RC_PENDING || viewer.phase==WV_RC_QUEUED {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName:active ? "cursorarrow.click.2":"eye")
                                .foregroundStyle(active ? Color.accentColor:.secondary)
                        }
                        Text(viewer.controlTitle).font(.callout.weight(.medium)).fixedSize(horizontal:false,vertical:true)
                        Spacer(minLength:4)
                        if active {
                            Button(L("raEnd"),action:viewer.endControl)
                                .keyboardShortcut(.cancelAction).buttonStyle(.borderedProminent)
                        } else if viewer.canRequest {
                            Button(L("raRequest"),action:viewer.requestControl)
                        }
                    }.padding(.horizontal,14).padding(.vertical,8).frame(minHeight:44)
                    Image(decorative:image,scale:1).resizable().scaledToFit()
                        .overlay {
                            if viewer.phase==WV_RC_ACTIVE {
                                AssistanceSurface(viewer:viewer,grant:viewer.stamp).id(viewer.stamp)
                            }
                        }
                        .frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.black)
                }
            } else {
                VStack(spacing:16){
                    if viewer.finished {
                        Image(systemName:"display.trianglebadge.exclamationmark").font(.largeTitle)
                    } else {ProgressView().controlSize(.large)}
                    Text(viewer.message).multilineTextAlignment(.center).frame(maxWidth:420)
                    Button(L(viewer.finished ? "close":"cancelConnect")){viewer.close()}
                        .keyboardShortcut(.cancelAction)
                }.padding()
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
