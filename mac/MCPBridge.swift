import AppKit
import SwiftUI

// The only component allowed to resolve an opaque tool argument to a real
// profile, terminal, framebuffer or invitation. Everything runs on MainActor.
@MainActor
final class AgentBridge: NSObject, ObservableObject {
    unowned let app: Application
    let transport=AgentTransport()
    private var timer:Timer?
    private var observers=[NSObjectProtocol]()
    private var peers=[String:DispatchSourceProcess]()
    private var readers=Set<String>()
    private let launch=UUID().uuidString
    private let defaults:UserDefaults
    private static let permissionsKey="MCPAlwaysAllow.v1"
    @Published private(set) var remembered=Set<AgentPermission>() {
        didSet {
            let persistent=remembered.filter{$0.action != .assistance}
            if persistent.isEmpty {defaults.removeObject(forKey:Self.permissionsKey)}
            else {defaults.set(try? JSONEncoder().encode(persistent),forKey:Self.permissionsKey)}
        }
    }
    @Published private(set) var enabled=false
    @Published private(set) var shared=Set<String>()
    @Published private(set) var temporary=Set<UUID>()
    @Published private(set) var failed=false
    @Published private(set) var grant:Grant? {
        didSet {refreshIndicator()}
    }
    private var indicator:NSStatusItem?
    private weak var stopCommand:NSMenuItem?
    private var approval:AgentApproval?
    private var busy=false
    private var locked=false
    #if PREVIEW
    var simulateDecision:Bool?
    func previewConnectionPrompt(_ call:AgentCall,action:AgentPermission.Action = .connect,
                                 scope:String = "sample",_ accept:@escaping ()->Void)->AgentApproval? {
        confirm(call,action,scope,L("connect"),"SSH   Studio\n127.0.0.1\n\n"+L("mcpConnect")) { [weak self] rule in
            self?.remember(rule)
            accept()
        }
        return approval
    }
    var previewStopButton:NSStatusBarButton? { indicator?.button }
    var previewStopCommand:NSMenuItem? { stopCommand }
    #endif

    struct Target {
        let id,label,kind,state,scope:String
        var session:Connection?
        var viewer:AssistanceViewer?
        var stamp:UInt64?
        var active:Bool { state=="active" }
    }
    @MainActor final class Grant {
        let owner, clientLabel:String
        let target:Target
        let permission:AgentPermission?
        let deadline=ContinuousClock.now + .seconds(900)
        var idle=ContinuousClock.now + .seconds(300)
        var lastFrame:AgentFrame?
        init(_ request:AgentRequest,_ target:Target,_ permission:AgentPermission?=nil){
            self.permission=permission
            owner=request.identity
            clientLabel=request.label
            self.target=target
        }
        func expired(at now:ContinuousClock.Instant)->Bool {now>=idle || now>=deadline}
    }

    init(app:Application) {
        self.app=app
        #if PREVIEW
        defaults=UserDefaults(suiteName:WindowMemory.suite)!
        #else
        defaults = .standard
        #endif
        super.init()
        shared=Set(defaults.stringArray(forKey:"MCPSharedProfiles.v1") ?? [])
        if let data=defaults.data(forKey:Self.permissionsKey),
           let stored=try? JSONDecoder().decode(Set<AgentPermission>.self,from:data) {
            remembered=stored.filter{$0.action != .assistance}
        }
    }
    func start() {
        profilesChanged()
        let nc=NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification,
                      NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(nc.addObserver(forName:event,object:nil,queue:.main){[weak self] _ in
                MainActor.assumeIsolated {self?.revokeAll()}
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName:NSApplication.didHideNotification,object:NSApp,queue:.main){[weak self] _ in
                MainActor.assumeIsolated {
                    self?.cancelApproval()
                    self?.endControl()
                }
        })
        for lock in [true,false] {
            observers.append(DistributedNotificationCenter.default().addObserver(
                forName:Notification.Name(lock ? "com.apple.screenIsLocked":"com.apple.screenIsUnlocked"),
                object:nil,queue:.main){[weak self] _ in
                    MainActor.assumeIsolated {
                        self?.locked=lock
                        if lock {self?.revokeAll()}
                    }
                })
        }
        if defaults.bool(forKey:"MCPEnabled.v1") {setEnabled(true)}
    }
    func setEnabled(_ requested:Bool) {
        failed=false
        if requested {
            guard transport.start({[weak self] in self?.handle($0)}) else {failed=true;return}
            if timer==nil {
                let task=Timer(timeInterval:0.4,repeats:true){[weak self] _ in
                    MainActor.assumeIsolated {self?.tick()}
                }
                RunLoop.main.add(task,forMode:.common)
                timer=task
            }
        } else {shutdown();remembered.removeAll()}
        enabled=requested
        defaults.set(requested,forKey:"MCPEnabled.v1")
    }
    func shutdown() {
        enabled=false
        revokeAll()
        timer?.invalidate()
        timer=nil
        transport.close()
        temporary.removeAll()
    }
    private func revokeAll() {
        endControl()
        cancelApproval()
        readers.removeAll()
        for token in peers.values {token.cancel()}
        peers.removeAll()
    }
    private func tick() {
        if NSApp.isHidden && grant != nil {endControl()}
        if let approval,!approval.call.pending {cancelApproval()}
        if let grant,!valid(grant) {endControl()}
        if !temporary.isEmpty {
            let liveIDs=temporary.filter{app.viewers[$0]?.finished==false}
            if liveIDs != temporary {temporary=liveIDs;prunePermissions()}
            else if remembered.contains(where:{$0.action == .assistance}) {prunePermissions()}
        }
    }
    private func track(_ request:AgentRequest)->Bool {
        let id=request.identity
        if peers[id] != nil {return true}
        guard peers.count<32,kill(request.pid,0)==0 else {return false}
        let watch=DispatchSource.makeProcessSource(identifier:request.pid,eventMask:.exit,queue:.main)
        watch.setEventHandler { [weak self] in
            guard let self else {return}
            self.peers.removeValue(forKey:id)?.cancel()
            self.readers.remove(id)
            if self.grant?.owner==id {self.endControl()}
            if self.approval?.call.request.identity==id {self.cancelApproval()}
        }
        peers[id]=watch
        watch.resume()
        return true
    }
    // A changed destination, account, protocol or tunnel requires a new opt-in.
    // Only digests are persisted in preferences, never private key paths.
    func binding(_ pc:PC)->String {
        var fields=[pc.id,pc.kind.rawValue,pc.host,pc.port,pc.user,pc.privateKey ?? "",pc.sshTunnel ?? ""]
        if let vpn=pc.vpn {fields += ["vpn",vpn]}
        if let tunnel=pc.sshTunnel,let ssh=app.m.computers.first(where:{$0.id==tunnel}) {
            fields += [ssh.host,ssh.port,ssh.user,ssh.privateKey ?? ""]
            if let vpn=ssh.vpn {fields += ["sshVPN",vpn]}
        }
        return AgentPermission.digest(fields)
    }
    private var listScope:String {
        AgentPermission.digest(shared.sorted()+temporary.map{$0.uuidString}.sorted())
    }
    private func prunePermissions() {
        let list=listScope
        let viewers=Set(temporary.compactMap { id in
            app.viewers[id].map {id.uuidString+"-"+String($0.stamp)}
        })
        let valid=remembered.filter { rule in
            switch rule.action {
            case .list:return rule.scope==list
            case .connect,.control:return shared.contains(rule.scope)
            case .assistance:return viewers.contains(rule.scope)
            }
        }
        if valid != remembered {remembered=valid}
    }
    func profilesChanged() {
        guard !shared.isEmpty || !remembered.isEmpty else {return}
        let current=shared.intersection(app.m.computers.map(binding))
        if current != shared {
            revokeAll()
            shared=current
            defaults.set(shared.sorted(),forKey:"MCPSharedProfiles.v1")
        }
        prunePermissions()
    }
    func resetPermissions() {
        revokeAll()
        remembered.removeAll()
    }
    private func remember(_ rule:AgentPermission?) {
        if let rule,!remembered.contains(rule) {remembered.insert(rule)}
    }
    func includes(_ pc:PC)->Bool {shared.contains(binding(pc))}
    func share(_ pc:PC,_ on:Bool) {
        revokeAll()
        let key=binding(pc)
        if on {shared.insert(key)} else {shared.remove(key)}
        prunePermissions()
        defaults.set(shared.sorted(),forKey:"MCPSharedProfiles.v1")
    }
    func share(_ viewer:AssistanceViewer,_ on:Bool) {
        revokeAll()
        if on {temporary.insert(viewer.id)} else {temporary.remove(viewer.id)}
        prunePermissions()
    }
    private func label(_ pc:PC)->String {
        if pc.name.isEmpty || pc.name==pc.host || pc.name==pc.address {
            return pc.kind.title+" "+String(pc.id.prefix(6))
        }
        return String(pc.name.filter{!$0.isNewline}.prefix(120))
    }
    private var profiles:[PC] {app.m.computers.filter(includes)}
    private func targets()->[Target] {
        let selected=Dictionary(uniqueKeysWithValues:profiles.map{($0.id,$0)})
        var result=app.m.sessions.compactMap { (row:Connection) -> Target? in
            guard let pid=row.profileId,let pc=selected[pid],pc.kind==row.kind else {return nil}
            return Target(id:launch+"-"+String(row.id),label:label(pc),kind:row.kind.title,
                          state:row.state,scope:binding(pc),session:row)
        }
        for id in temporary {
            guard let viewer=app.viewers[id],viewer.image != nil,!viewer.finished else {continue}
            result.append(Target(id:id.uuidString,label:L("raTitle"),kind:"MSRA",
                                 state:viewer.phase==WV_RC_ACTIVE ? "active":"viewOnly",
                                 scope:id.uuidString+"-"+String(viewer.stamp),viewer:viewer,stamp:viewer.stamp))
        }
        return result
    }
    private func live(_ target:Target)->Bool {
        guard let current=targets().first(where:{$0.id==target.id}),current.active,
              current.stamp==target.stamp,current.scope==target.scope else {return false}
        if let viewer=current.viewer {return viewer.controlCurrent}
        return true
    }
    private func valid(_ g:Grant)->Bool {
        enabled && !locked && !NSApp.isHidden && !app.terminating && grant===g && readers.contains(g.owner) &&
        !g.expired(at:.now) && live(g.target)
    }
    // An explicit Stop must also prevent silent re-acquisition by this client.
    @objc func stop() {
        if let permission=grant?.permission {remembered.remove(permission)}
        endControl()
    }
    private func endControl() {
        if let id=grant?.target.session?.id {
            app.sshPanels[id]?.files?.endAgentSelection()
        }
        app.m.clipboard.agentSession=nil
        grant=nil
    }
    private func cancelApproval() {
        guard let approval else {return}
        self.approval=nil
        approval.close()
        approval.call.reject("Request cancelled or expired.")
    }
    private func confirm(_ call:AgentCall,_ action:AgentPermission.Action,_ scope:String,
                         _ title:String,_ detail:String,_ accept:@escaping (AgentPermission?)->Void) {
        guard approval==nil,app.win.attachedSheet==nil,NSApp.modalWindow==nil else {
            call.reject("Winvela is waiting for another decision.");return
        }
        let permission=call.verifiedClient.map {
            AgentPermission($0,agent:call.request.agent,action:action,scope:scope)
        }
        if let permission,remembered.contains(permission) {
            guard call.pending,enabled,!locked,!NSApp.isHidden,!app.terminating else {
                call.reject("MCP unavailable.");return
            }
            accept(permission)
            return
        }
        let panel=AgentApproval(call,title:title,detail:detail,action:action) { [weak self] choice in
            guard let self,self.approval?.call===call else {return}
            guard choice != .deny else {
                self.approval=nil
                call.reject("Declined or expired.");return
            }
            // Finish closing the prompt before opening or changing a session.
            // Cancellation, locking or revocation during this turn still wins.
            DispatchQueue.main.async { [weak self] in
                guard let self,self.approval?.call===call else {return}
                self.approval=nil
                guard call.pending,self.enabled,!self.locked,!self.app.terminating,
                      self.app.win.attachedSheet==nil,NSApp.modalWindow==nil else {
                    call.reject("Declined or expired.");return
                }
                accept(choice == .always ? permission:nil)
            }
        }
        approval=panel
        #if !PREVIEW
        NSApp.activate()
        #endif
        panel.makeKeyAndOrderFront(nil)
        #if PREVIEW
        if let decision=simulateDecision {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.1) { [weak self] in
                guard self?.approval===panel else {return}
                (decision ? panel.allowButton : panel.cancelButton).performClick(nil)
            }
        }
        #endif
    }
    // A menu-bar control follows the grant across windows and Spaces without
    // obscuring the desktop. Keep a second way to stop if macOS hides the item.
    func addStopCommand(to menu:NSMenu) {
        let item=menu.addItem(withTitle:L("mcpStopControl"),action:#selector(stop),keyEquivalent:"")
        item.target=self
        stopCommand=item
        refreshIndicator()
    }

    private func refreshIndicator() {
        stopCommand?.isHidden = grant == nil
        guard let grant else {
            stopCommand?.toolTip=nil
            if let indicator {NSStatusBar.system.removeStatusItem(indicator)}
            indicator=nil
            return
        }
        if indicator == nil {
            let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
            indicator=item
            if let button=item.button {
                let icon=NSImage(systemSymbolName:"stop.circle.fill",accessibilityDescription:nil)?
                    .withSymbolConfiguration(.init(paletteColors:[.systemRed]))
                icon?.isTemplate=false
                button.image=icon
                button.imagePosition = .imageLeading
                button.title="MCP"
                button.target=self
                button.action=#selector(stop)
            }
        }
        let action=L("mcpStopControl")
        let detail=grant.target.kind+"   "+grant.target.label+"\n"+grant.clientLabel
        stopCommand?.toolTip=detail
        indicator?.button?.toolTip=action+"\n"+detail
        indicator?.button?.setAccessibilityLabel(action)
        indicator?.button?.setAccessibilityHelp(detail)
    }

    private func handle(_ call:AgentCall) {
        let r=call.request
        guard enabled,!app.terminating,!locked,call.pending,track(r) else {call.reject("MCP unavailable.");return}
        tick()
        if !readers.contains(r.identity) {
            guard r.name=="winvela_list_connections" || r.name=="winvela_list_sessions" else {
                call.reject("Call winvela_list_connections or winvela_list_sessions first.");return
            }
            let selection=listScope
            confirm(call,.list,selection,L("mcpTitle"),L("mcpRead")) { [weak self] rule in
                guard let self,self.listScope==selection else {call.reject("Selection changed.");return}
                self.remember(rule)
                self.readers.insert(r.identity)
                self.handle(call)
            }
            return
        }
        switch r.name {
        case "winvela_list_connections":
            let rows=profiles.map{["profileId":$0.id,"label":label($0),"protocol":$0.kind.title]}
            call.finish(["profiles":rows]);return
        case "winvela_list_sessions":
            call.finish(["sessions":targets().map{summary($0,r.identity)}]);return
        case "winvela_request_connection":
            guard let pc=profiles.first(where:{$0.id==r.arguments.profileId}) else {
                call.reject("Profile not available.");return
            }
            let key=binding(pc)
            let route=pc.vpn ?? app.m.inheritedVPN(pc)
            let label=app.m.vpns.first{$0.id==route}?.name ?? L("error.vpnMissing")
            let via=route == nil ? "" : "\nVPN   "+label
            let detail=pc.kind.title+"   "+pc.title+"\n"+pc.address+via+"\n\n"+L("mcpConnect")
            confirm(call,.connect,key,L("connect"),detail) { [weak self] rule in
                guard let self,self.readers.contains(r.identity),self.binding(pc)==key,
                      self.profiles.contains(pc) else {call.reject("Selection changed.");return}
                self.connect(call,pc,rule)
            }
            return
        default:break
        }
        guard let target=targets().first(where:{$0.id==r.arguments.sessionId}) else {
            call.reject("Session not available.");return
        }
        switch r.name {
        case "winvela_session_stats":
            var result=summary(target,r.identity)
            if let s=target.session {
                result["transport"]=s.transport
                if s.kind == .rdp && s.rtt>0 {result["rttMs"]=s.rtt}
                if !s.kind.usesSSH {result["frameUpdates"]=s.frames}
            }
            if let (w,h)=size(target) {result["width"]=w;result["height"]=h}
            call.finish(result)
        case "winvela_release_control":
            guard grant?.owner==r.identity,grant?.target.id==target.id else {call.reject("No matching grant.");return}
            endControl()
            call.finish(["released":true])
        case "winvela_request_control":
            guard live(target) else {
                call.reject("Wait for an active session. Remote Assistance also needs control approved in Windows.");return
            }
            if let grant {
                if grant.owner==r.identity && grant.target.id==target.id {call.finish(summary(target,r.identity))}
                else {call.reject("Release the current session first.")}
                return
            }
            if target.session?.kind == .rdp && app.m.clipboard.files.busy {
                call.reject("Wait for the clipboard file transfer to finish.");return
            }
            let destination=target.session?.address ?? target.viewer?.address ?? ""
            let detail=target.kind+"   "+target.label+"\n"+destination+"\n\n"+L("mcpControl")
            confirm(call,target.viewer==nil ? .control:.assistance,target.scope,L("mcpTitle"),detail){ [weak self] rule in
                guard let self,self.readers.contains(r.identity),self.grant==nil,self.live(target) else {
                    call.reject("Session changed.");return
                }
                if let id=target.session?.id {self.app.showSession(id)}
                else if let window=target.viewer?.window {self.app.front(window)}
                guard call.pending,self.live(target) else {call.reject("No longer active.");return}
                if let row=target.session,row.kind == .rdp {
                    let canvas=self.app.windows[row.id]?.desktop.canvas ?? self.app.area.canvas
                    guard canvas.id==row.id,!self.app.m.clipboard.files.busy else {
                        call.reject("Desktop unavailable or transfer in progress.");return
                    }
                    self.app.m.clipboard.suspendForAgent(canvas)
                }
                self.remember(rule)
                self.grant=Grant(r,target,rule)
                call.finish(self.summary(target,r.identity))
            }
        default:
            guard let g=grant,g.owner==r.identity,g.target.id==target.id,valid(g),call.pending else {
                call.reject("Requires winvela_request_control for this session.");return
            }
            guard !busy else {call.reject("A frame is being prepared. Retry after it returns.");return}
            let window=target.viewer?.window ?? target.session.flatMap{ s in
                app.windows[s.id]?.window ?? (app.m.active==s.id ? app.win:nil)
            }
            guard approval==nil,let window,window.isVisible,!window.isMiniaturized,window.attachedSheet==nil,
                  !NSApp.isHidden,NSApp.modalWindow==nil else {
                call.reject("Show this session in Winvela and close any local dialog first.");return
            }
            g.idle = .now + .seconds(300)
            perform(call,target,g)
        }
    }

    private func connect(_ call:AgentCall,_ pc:PC,_ rule:AgentPermission?) {
        // No access to the editor's unsaved credentials. No implicit mic
        // permission, certificate acceptance, host-key decision or retry.
        guard pc.remember || pc.privateKey != nil else {
            if !app.m.dirty {app.library();app.m.select(pc)}
            call.reject("Sign in manually in Winvela. Never send passwords over MCP.");return
        }
        let result=app.m.call(["op":"connectSaved","profile":pc.id,"allowMicrophone":false,
                               "size":app.initialSize(profile:pc.id,separate:pc.separate)])
        guard let id=result.id else {
            if let issue=result.error {app.m.tell(issue,true,source:pc.title)}
            call.reject("Check the connection in Winvela.");return
        }
        if call.pending {remember(rule)}
        app.geometry.profiles[id]=pc.id
        if pc.separate {app.detach(id)} else {app.showSession(id)}
        call.finish(["requested":true,"sessionId":launch+"-"+String(id)])
    }

    private func summary(_ t:Target,_ owner:String)->[String:Any] {
        var result:[String:Any]=["sessionId":t.id,"label":t.label,"protocol":t.kind,"state":t.state,
            "controlled":grant?.owner==owner && grant?.target.id==t.id]
        if let id=t.session?.profileId {result["profileId"]=id}
        return result
    }
    private func size(_ target:Target)->(Int,Int)? {
        if let img=target.viewer?.image {return (img.width,img.height)}
        var w:UInt32=0,h:UInt32=0
        guard let s=target.session,vc_mcp_frame(app.m.core,s.id,nil,nil,&w,&h) else {return nil}
        return (Int(w),Int(h))
    }

    private func perform(_ call:AgentCall,_ t:Target,_ g:Grant) {
        let r=call.request,a=r.arguments
        let workspace=t.session.flatMap{app.sshPanels[$0.id]}
        let unavailable="Unavailable for this session or invalid arguments."
        if let browser=workspace?.files {
            switch r.name {
            case "winvela_sftp_list":call.finish(browser.agentList(offset:a.offset ?? 0))
            case "winvela_sftp_open" where browser.agentOpen(a.path ?? ""):call.finish(["listing":true])
            case "winvela_sftp_transfer" where browser.agentTransfer(download:a.name):call.finish(["waitingForLocalSelection":true])
            default:call.reject(unavailable)
            }
            return
        }
        if let console=workspace?.console {
            if r.name=="winvela_terminal",let rows=console.agentRows() {call.finish(["rows":rows]);return}
            let bytes:Data?
            switch r.name {
            case "winvela_type_text":bytes=a.text.map{Data($0.utf8)}
            case "winvela_key":bytes=AgentEvent.terminalKey(a.key ?? "")
            default:bytes=nil
            }
            guard let bytes,console.agentWrite(bytes) else {call.reject(unavailable);return}
            call.finish(["queued":true]);return
        }
        guard t.session?.kind.usesSSH != true else {call.reject(unavailable);return}
        let events:[AgentEvent]
        switch r.name {
        case "winvela_screenshot":
            guard let img=t.viewer?.image ?? t.session.flatMap({AgentImage.read(app.m,$0.id)}) else {
                call.reject("Waiting for the first frame.");return
            }
            let frame=AgentFrame(img)
            busy=true
            DispatchQueue.global(qos:.userInitiated).async {
                let jpeg=frame.jpeg(img)
                DispatchQueue.main.async {
                    self.busy=false
                    guard let jpeg,self.valid(g),call.pending else {call.reject("Frame unavailable.");return}
                    g.lastFrame=frame
                    call.finish(["frameId":frame.id,"width":frame.width,"height":frame.height,
                                 "sessionId":t.id,"origin":"top-left"],image:jpeg)
                }
            }
            return
        case "winvela_mouse":
            guard let frame=g.lastFrame,let (w,h)=size(t),frame.sourceWidth==w,frame.sourceHeight==h,
                  let mouse=AgentEvent.pointer(a,frame:frame) else {
                call.reject("Use coordinates and frameId from a fresh screenshot.");return
            }
            events=mouse
        case "winvela_key":
            guard let chord=AgentEvent.chord(a.key ?? "") else {call.reject("Unsupported key.");return}
            events=chord
        case "winvela_type_text":
            guard let text=a.text,t.viewer==nil || text.utf16.count<=96 else {call.reject(unavailable);return}
            events=text.utf16.map{AgentEvent(2,UInt32($0))}
        default:call.reject(unavailable);return
        }
        guard valid(g),call.pending else {call.reject("Control ended.");return}
        for event in events {
            if let id=t.session?.id {vc_input(app.m.core,id,event.kind,event.code,event.x,event.y)}
            else if let viewer=t.viewer,let stamp=g.target.stamp,
                    !viewer.send(stamp,event.kind,event.code,event.x,event.y) {
                stop();call.reject("Windows control unavailable.");return
            }
        }
        call.finish(["queued":true])
    }
}
