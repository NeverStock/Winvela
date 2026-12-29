import AppKit
import SwiftUI

struct PCAudio: Codable, Hashable {
    var playback=false
    var microphone=false
    var live=false
}

enum DesktopProtocol: String, Codable, CaseIterable {
    case rdp, vnc, ssh, sftp
    var title:String { rawValue.uppercased() }
    var usesSSH:Bool { self == .ssh || self == .sftp }
    var defaultPort:String {
        switch self {
        case .rdp:return "3389"
        case .vnc:return "5900"
        case .ssh,.sftp:return "22"
        }
    }
    var icon:String {
        switch self {
        case .ssh:return "terminal"
        case .sftp:return "folder"
        default:return "desktopcomputer"
        }
    }
    var passwordHint:String {
        switch self {
        case .rdp:return L("passwordHint")
        case .vnc:return "VNC (1–8 ASCII)"
        case .ssh,.sftp:return L("sshPassword")
        }
    }
    var forgetTitle:String { L(usesSSH ? "sshForget":"forgetCert") }
}

struct PC: Codable, Identifiable, Hashable {
    var kind: DesktopProtocol = .rdp
    var id = ""
    var name = ""
    var host = ""
    var port = "3389"
    var user = ""
    var folder = ""
    var size = [1280, 800]
    var scale = 100
    var fit = true
    var separate = false
    var udp = true
    var audio = PCAudio()
    var remember = false
    // nil selects password login. An empty value is an unfinished key selection.
    var privateKey: String?
    var sshTunnel: String?
    var vpn: String?
    var address: String {
        port == kind.defaultPort ? host : (host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)")
    }
    var title: String { name.isEmpty ? (host.isEmpty ? L("newPC") : host) : name }
    func matches(_ other: PC) -> Bool {
        kind == other.kind && host.lowercased() == other.host.lowercased() && port == other.port && user == other.user && sshTunnel == other.sshTunnel
    }
    var object: Any { (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(self))) ?? [:] }
}

struct Connection: Decodable, Identifiable, Equatable {
    let id: UInt64
    let name, address, state: String
    let udp, rtt, scale: Int
    let audio: Int
    let frames: UInt64
    let fit: Bool
    let fp, cn, message: String?
    let changed, current: Bool?
    let previous: String?
    var tunneled: Bool?
    var vpn: Bool?
    var profileId: String?
    var kind: DesktopProtocol = .rdp
    var transport: String { (vpn == true ? "VPN  " : "") + channel }
    private var channel: String {
        if kind.usesSSH {return kind.title}
        if kind == .vnc {return tunneled == true ? "VNC (SSH)" : "VNC (TCP)"}
        return udp == 2 ? "TCP + UDP" : udp == 1 ? "UDP…" : "TCP"
    }
    var status: String {
        switch state {
        case "verify": return L(kind.usesSSH ? "sshVerify":"verifying")
        case "active": return transport
        default: return L("connecting")
        }
    }
}

struct Reply: Decodable {
    var error, warning: String?
    var items: [PC]?
    var vpns: [VPNProfile]?
    var vpnID, vpnStamp: String?
    var vpnLogin: Bool?
    var pins: [String:String]?
    var folders: [String]?
    var point: [Double]?
    var pc: PC?
    var id: UInt64?
    var sessions: [Connection]?
    var count, skipped: Int?
}

func unpack(_ ptr: UnsafeMutablePointer<CChar>?) -> Reply {
    guard let ptr else {return Reply(error:"error.reply")}
    defer { vc_release(ptr) }
    do {
        return try JSONDecoder().decode(Reply.self, from: Data(bytes:ptr,count:strlen(ptr)))
    } catch {
        return Reply(error:"error.reply")
    }
}
func json(_ value: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject:value) else {return "{}"}
    return String(decoding:data,as:UTF8.self)
}

struct ImportList: Identifiable {
    let id = UUID()
    var items: [PC]
    var folder: String
    var skipped, duplicates: Int
}

@MainActor
final class Model: ObservableObject {
    let core: UnsafeMutableRawPointer
    weak var app: Application?
    @Published var computers = [PC]()
    @Published var vpns = [VPNProfile]()
    func inheritedVPN(_ pc:PC)->String? {computers.first{$0.id==pc.sshTunnel && $0.kind == .ssh}?.vpn}
    @Published var folders = [String]()
    @Published private(set) var askingForMic=false
    @Published var pc = PC() {
        didSet {
            if oldValue.id==pc.id && oldValue.audio != PCAudio() &&
               (oldValue.host.caseInsensitiveCompare(pc.host) != .orderedSame || oldValue.port != pc.port) {
                pc.audio=PCAudio()
            }
            if !oldValue.matches(pc) || oldValue.privateKey != pc.privateKey || oldValue.id != pc.id {
                if !password.isEmpty { password="" }
                if !passphrase.isEmpty { passphrase="" }
            }
        }
    }
    @Published private(set) var pins=[String:String]()
    @Published var password = ""
    @Published var passphrase = ""
    @Published var search = ""
    @Published private var noticeID=""
    private var noticePrefix=""
    private var noticeCount:Int?
    var notice:String {
        guard !noticeID.isEmpty else{return ""}
        if let count=noticeCount {return L(noticeID)+" "+String(count)}
        let body=noticeID.hasPrefix("error.") ? messageText(noticeID):L(noticeID)
        return noticePrefix.isEmpty ? body:noticePrefix+"\n"+body
    }
    @Published var isError = false
    @Published var importing = false
    @Published var invitation:AssistanceInvitation?
    @Published var review: ImportList?
    @Published var sessions = [Connection]()
    // The main window can switch between sessions. Additional windows each
    // display exactly one of the same live Rust sessions.
    @Published var active: UInt64?
    let clipboard=SharedClipboard()
    var rawInput=[UInt64:Bool]()
    func session(_ id:UInt64)->Connection? {sessions.first{$0.id==id}}
    @Published var focus: String = ""
    var position = CGPoint(x:0.5,y:0)
    var current: Connection? { sessions.first{$0.id == active} }
    var saved: PC? {computers.first{$0.id == pc.id}}
    var hasPassword: Bool {pc.privateKey == nil && pc.remember && saved?.remember == true && saved?.matches(pc) == true}
    var dirty: Bool { pc != (saved ?? PC()) || !password.isEmpty }
    var names: [String] {folders.sorted{$0.localizedStandardCompare($1) == .orderedAscending}}

    init(directory:String) {
        core = vc_open(directory, wakeUI)!
        let data = call(["op":"list"])
        absorb(data)
        if let first = computers.first {pc = first}
        if let point = data.point, point.count == 2 {position=CGPoint(x:point[0],y:point[1])}
    }
    deinit { vc_close(core) }
    func call(_ args:[String:Any],pass:String = "") -> Reply {
        if pass.utf8.contains(0) {return Reply(error:"error.character")}
        return unpack(vc_request(core,json(args),pass))
    }
    func tell(_ text:String,_ error:Bool=false,source:String="",count:Int?=nil){
        noticeCount=count
        noticePrefix=source
        noticeID=text
        isError=error
    }
    func absorb(_ data:Reply) {
        if let profiles = data.vpns {vpns=profiles}
        if let pins = data.pins {self.pins=pins}
        if let items = data.items,items != computers {
            computers=items
            app?.agents.profilesChanged()
        }
        if let groups = data.folders {folders=groups}
        if let msg=data.error ?? data.warning, !msg.isEmpty {tell(msg,true)}
    }
    func savePoint(_ p:CGPoint){
        position=p
        let result=call(["op":"position","point":[p.x,p.y]])
        if let error=result.error {tell(error,true)}
    }
    func confirm(_ title:String,_ detail:String,_ button:String)->Bool {
        let alert=NSAlert()
        alert.messageText=title
        alert.informativeText=detail
        alert.addButton(withTitle:button).hasDestructiveAction=true
        alert.addButton(withTitle:L("cancel")).keyEquivalent="\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }
    func discard()->Bool {
        !dirty || confirm(L("leave"), L("discardWarning"),L("discard"))
    }
    func select(_ value:PC){
        if value.id==pc.id && !value.id.isEmpty {return}
        guard discard() else {return}
        pc=value
        password=""
        passphrase=""
        tell("")
        focus = value.id.isEmpty ? "name" : ""
    }
    func selectProtocol(_ kind:DesktopProtocol) {
        guard pc.id.isEmpty, pc.kind != kind else{return}
        let port=pc.port==pc.kind.defaultPort || pc.port.isEmpty ? kind.defaultPort : pc.port
        pc=PC(kind:kind,name:pc.name,host:pc.host,port:port,folder:pc.folder,
              fit:kind == .rdp,separate:pc.separate,udp:kind == .rdp,vpn:pc.vpn)
        tell("")
    }
    func selectKeyLogin(_ enabled:Bool) {
        guard pc.kind.usesSSH, enabled != (pc.privateKey != nil) else {return}
        pc.privateKey = enabled ? (saved?.privateKey ?? "") : nil
        tell("")
    }
    func choosePrivateKey() {
        guard pc.kind.usesSSH, let current=pc.privateKey else {return}
        let panel=NSOpenPanel()
        panel.title=L("sshPrivateKey")
        panel.canChooseFiles=true
        panel.canChooseDirectories=false
        panel.allowsMultipleSelection=false
        panel.showsHiddenFiles=true
        panel.resolvesAliases=false
        panel.directoryURL=current.isEmpty
            ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh",isDirectory:true)
            : URL(fileURLWithPath:current).deletingLastPathComponent()
        guard panel.runModal() == .OK, let url=panel.url, url.isFileURL else {return}
        guard let flags=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.isAliasFileKey]),
              flags.isRegularFile==true, flags.isSymbolicLink != true, flags.isAliasFile != true,
              FileManager.default.isReadableFile(atPath:url.path) else {
            tell("error.sshPrivateKey",true)
            return
        }
        pc.privateKey=url.path
        tell("")
        focus="passphrase"
    }
    func save(connect:Bool=false,separate:Bool?=nil){
        guard !askingForMic else{return}
        if pc.privateKey == "" {
            tell("error.sshPrivateKey",true)
            return
        }
        if connect && pc.kind != .vnc && pc.user.trimmingCharacters(in:.whitespaces).isEmpty {
            tell("error.user",true)
            focus="user"
            return
        }
        switch Microphone.current(connect && pc.kind == .rdp && pc.audio.microphone) {
        case .ask:
            let selected=pc
            askingForMic=true
            Task { @MainActor [weak self] in
                let granted=await Microphone.request()
                guard let self else{return}
                self.askingForMic=false
                guard self.pc==selected,self.app?.terminating != true else{return}
                if granted || Microphone.continueWithoutInput(){
                    self.submit(connect:true,separate:separate,allowMicrophone:granted)
                }
            }
        case .denied:
            if Microphone.continueWithoutInput(){
                submit(connect:true,separate:separate,allowMicrophone:false)
            }
        case .disabled: submit(connect:connect,separate:separate,allowMicrophone:false)
        case .allowed: submit(connect:connect,separate:separate,allowMicrophone:true)
        }
    }
    private func submit(connect:Bool,separate:Bool?,allowMicrophone:Bool) {
        let openSeparately=separate ?? pc.separate
        let initial=app?.initialSize(profile:pc.id,separate:openSeparately) ?? [1600,1000]
        let keyLogin=pc.privateKey != nil
        let result=call(["op":connect ? "connect":"save","pc":pc.object,"size":initial,"allowMicrophone":allowMicrophone],
                        pass:keyLogin ? (connect ? passphrase : "") : password)
        if let problem=result.error {
            tell(problem,true)
            if problem.hasPrefix("error.password") || problem.hasPrefix("error.keychain") || problem=="error.vncPassword"{focus="password"}
            return
        }
        password=""
        passphrase=""
        if let updated=result.pc, !connect || (pc.remember && !keyLogin) {pc=updated;search=""}
        tell(connect ? "" : "saved")
        absorb(result)
        if let id=result.id {
            if let profile=result.pc?.id,computers.contains(where:{$0.id==profile}) {
                app?.geometry.profiles[id]=profile
            }
            if openSeparately {app?.detach(id)} else {app?.showSession(id)}
        }
    }
    func forgetCertificate(_ pc:PC, fingerprint:String){
        let title=pc.kind.forgetTitle
        let key=pc.kind.usesSSH ? fingerprint:"SHA-256\n"+fingerprint
        guard confirm(title+"?",pc.address+"\n\n"+key,title) else{return}
        let result=call(["op":"forgetCertificate","profile":pc.id,"fp":fingerprint])
        if result.error==nil {tell("")}
        absorb(result)
    }
    func remove(){
        guard let record=saved,confirm(L("deletePCQuestion",record.name),L("deleteWarning"),L("delete")) else{return}
        let result=call(["op":"delete","profile":record.id])
        if result.error==nil {
            app?.geometry.forget(record.id)
            pc=result.items?.first ?? PC()
            password=""
            passphrase=""
            tell("deleted")
        }
        absorb(result)
    }
    func folder(_ old:String?=nil, remove:Bool=false){
        let alert=NSAlert()
        var name=""
        if remove {
            guard let old,confirm(L("deleteFolderQuestion",old),L("keepPCs"),L("delete")) else{return}
        }else{
            alert.messageText=old==nil ? L("newFolder") : L("renameFolder")
            let field=NSTextField(string:old ?? "")
            field.frame=NSRect(x:0,y:0,width:282,height:24)
            field.placeholderString=L("folderName")
            alert.accessoryView=field
            alert.addButton(withTitle:old==nil ? L("create"):L("save"))
            alert.addButton(withTitle:L("cancel")).keyEquivalent="\u{1b}"
            alert.window.initialFirstResponder=field
            guard alert.runModal() == .alertFirstButtonReturn else{return}
            name=field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            if name.isEmpty {tell("error.folder",true);return}
        }
        var args:[String:Any]=["op":"folder","name":name]
        if let old {args["old"]=old}
        let result=call(args)
        if result.error==nil {
            if pc.folder==old || old==nil {pc.folder=name}
            tell(remove ? "folderDeleted":"folderSaved")
            search=""
        }
        absorb(result)
    }
    func load(_ paths:[String]?){
        guard !importing,review==nil,invitation==nil else{return}
        importing=true
        tell("")
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let data:Reply
            if let paths { data=unpack(vc_sources(json(paths))) }else{data=unpack(vc_sources(nil))}
            DispatchQueue.main.async { [weak self] in self?.stage(data,windows:paths==nil) }
        }
    }
    func stage(_ data:Reply,windows:Bool){
        importing=false
        if let e=data.error {tell(e,true);return}
        let all=data.items ?? []
        var rows=[PC]()
        for item in all where !(computers+rows).contains(where:{$0.matches(item) && $0.name.lowercased()==item.name.lowercased()}){
            rows.append(item)
        }
        if rows.isEmpty {tell(all.isEmpty ? "nothingToImport" : "alreadyImported",true);return}
        review=ImportList(items:rows,folder:windows ? "Windows App" : "",skipped:data.skipped ?? 0,duplicates:all.count-rows.count)
    }
    func finishImport(_ selected:[PC],_ group:String){
        let folder=names.first{$0.lowercased()==group.lowercased()} ?? group
        let before=computers.count
        let keep=dirty
        let data=call(["op":"import","rows":selected.map{$0.object},"folder":folder])
        review=nil
        absorb(data)
        guard data.error==nil else{return}
        search=""
        if !keep && computers.count>before {pc=computers[before]}
        tell("added",count:data.count ?? 0)
    }
}
