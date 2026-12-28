import SwiftUI
import UniformTypeIdentifiers

extension AssistanceInvitation.Failure {
    var message:String {
        switch self {
        case .invalid:return L("error.raFile")
        case .unsupported:return L("error.raFormat")
        case .expired:return L("error.raExpired")
        case .future:return L("error.raFuture")
        case .password:return L("error.raPassword")
        }
    }
}

extension Application {
    @objc func inspectInvitation() {
        guard win.attachedSheet==nil,!m.importing,m.review==nil,m.invitation==nil else {return}
        library()
        let panel=NSOpenPanel()
        panel.title=L("raOpen")
        panel.canChooseDirectories=false
        panel.allowsMultipleSelection=false
        panel.resolvesAliases=false
        if let type=UTType(filenameExtension:"msrcIncident"){panel.allowedContentTypes=[type]}
        panel.beginSheetModal(for:win){ [weak self] result in
            guard result == .OK,let url=panel.url else {return}
            self?.reviewInvitation(url)
        }
    }

    func reviewInvitation(_ url:URL){
        guard !m.importing,m.review==nil,m.invitation==nil else {return}
        do {
            let invitation=try AssistanceInvitation(file:url)
            try invitation.checkTime()
            m.invitation=invitation
        }catch{
            let alert=NSAlert()
            alert.alertStyle = .warning
            alert.messageText=L("raTitle")
            alert.informativeText=((error as? AssistanceInvitation.Failure) ?? .invalid).message
            alert.addButton(withTitle:L("close"))
            alert.beginSheetModal(for:win)
        }
    }
}

struct InvitationView:View {
    let invitation:AssistanceInvitation
    let open:(AssistanceViewer)->Void
    let close:()->Void
    @LocalState private var password=""
    @LocalState private var issue=""
    @LocalState private var result:AssistanceInvitation.Details?
    @LocalState private var selected:AssistanceInvitation.Endpoint?
    @FocusState private var focus:Bool

    #if PREVIEW
    static func example(_ invitation:AssistanceInvitation,_ details:AssistanceInvitation.Details)->Self {
        var view=Self(invitation:invitation,open:{_ in},close:{})
        view._result=LocalState(initialValue:details)
        view._selected=LocalState(initialValue:details.endpoints.first)
        return view
    }
    #endif

    private func inspect() {
        do {
            result=try invitation.inspect(password:password)
            if result?.supportsViewing != true {password=""}
            issue=""
        }catch {
            issue=((error as? AssistanceInvitation.Failure) ?? .invalid).message
            password=""
            focus=true
        }
    }
    private func connect(){
        guard let result,let selected else {return}
        defer {password=""}
        do {
            try invitation.checkTime()
            let viewer=try AssistanceViewer(invitation,result,selected,password)
            close()
            open(viewer)
        } catch {
            self.result=nil
            self.selected=nil
            issue=(error as? AssistanceInvitation.Failure)?.message ?? L("error.networkInit")
            focus=true
        }
    }
    private var expiration:String {
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:Language.shared.code)
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter.string(from:invitation.end)
    }
    var body:some View {
        TimelineView(.periodic(from:.now,by:1)){ moment in
            let expired=moment.date>=invitation.end
            VStack(alignment:.leading,spacing:16){
                HStack(spacing:14) {
                    Image(systemName:"person.2.fill").font(.system(size:32)).foregroundStyle(Color.accentColor)
                    VStack(alignment:.leading,spacing:4){
                        Text(L("raTitle")).font(.title2.bold())
                        Text(verbatim:"Windows Remote Assistance").foregroundStyle(.secondary)
                    }
                }
                GroupBox {
                    VStack(alignment:.leading,spacing:9){
                        HStack{Text(L("name")).foregroundStyle(.secondary);Spacer();Text(verbatim:invitation.sender).lineLimit(2)}
                        Divider()
                        HStack{Text(L("raEnds")).foregroundStyle(.secondary);Spacer();Text(verbatim:expiration)}
                    }.padding(6)
                }
                if result==nil && !expired {
                    Text(L("raOffline")).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                if expired {
                    Label(L("error.raExpired"),systemImage:"clock.badge.exclamationmark").foregroundStyle(.orange)
                } else if result==nil {
                    SecureField(L("raPass"),text:$password)
                        .textFieldStyle(.roundedBorder).controlSize(.large).focused($focus)
                    if !issue.isEmpty {
                        Label(issue,systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                } else if let result {
                    Label(L("raAddresses"),systemImage:"network").font(.headline)
                    List(result.endpoints,id:\.self,selection:$selected){ entry in
                        Text(verbatim:entry.address).font(.system(.body,design:.monospaced))
                            .lineLimit(1).truncationMode(.middle).help(entry.address)
                    }.listStyle(.bordered).frame(height:CGFloat(min(4,result.endpoints.count)*26+10))
                    .disabled(!result.supportsViewing)
                    VStack(alignment:.leading,spacing:6){
                        Text(L("raKey")).font(.headline)
                        Text(verbatim:result.fingerprint).font(.system(.caption,design:.monospaced))
                            .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    }
                    Label(L(result.supportsViewing ? "raHint" : "raLegacy"),
                          systemImage:result.supportsViewing ? "eye" : "lock.trianglebadge.exclamationmark")
                        .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    if let selected,selected.address.count>46 {
                        Text(verbatim:selected.address).font(.system(.callout,design:.monospaced))
                            .fixedSize(horizontal:false,vertical:true)
                    }
                }
                HStack{
                    Spacer()
                    Button(L("close")){password="";close()}.keyboardShortcut(.cancelAction)
                    if !expired && result==nil {
                        Button(L("raCheck"),action:inspect).keyboardShortcut(.defaultAction)
                            .disabled(password.isEmpty || password.utf8.count>128)
                    } else if !expired && result?.supportsViewing==true {
                        Button(L("raView"),action:connect).buttonStyle(.borderedProminent)
                            .disabled(selected==nil)
                    }
                }.controlSize(.large)
            }.padding(24).frame(width:480)
            .onChange(of:expired){_,value in if value {password="";result=nil}}
        }.onAppear{focus=result==nil}.onDisappear{password=""}
    }
}
