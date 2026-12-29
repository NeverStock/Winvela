import SwiftUI
import UniformTypeIdentifiers

// Called by a Rust worker. The callback only enqueues work on the main run loop.
func wakeUI(){
    DispatchQueue.main.async{ (NSApp.delegate as? Application)?.pulse() }
}

extension NSToolbarItem.Identifier{
    static let create = Self("CreateComputer")
    static let folder = Self("CreateFolder")
    static let live = Self("LiveSessions")
    static let transfer = Self("ImportComputers")
}

@MainActor
final class Application:NSObject, NSApplicationDelegate, NSWindowDelegate, NSToolbarDelegate {
    var win:NSWindow!
    var m:Model!
    let split=NSSplitViewController()
    var bar:NSToolbar!
    var area:Workspace!
    private(set) var sshPanels=[UInt64:SSHWorkspace]()
    let geometry=WindowMemory()
    private var tick:Timer?
    private var updating=false
    var windows=[UInt64:SessionWindow](){
        willSet{m?.objectWillChange.send()}
    }
    weak var inputWindow:NSWindow?
    weak var inputCanvas:Canvas?
    var terminating=false
    private var verifying=[UInt64:NSAlert]()
    private var liveItem:NSToolbarItem?
    private var observer:Any?
    var settingsWindow: SettingsWindow?
    var viewers=[UUID:AssistanceViewer]()
    lazy var updates = Updates(app:self)
    lazy var agents = AgentBridge(app:self)
    private var clipboardCommands=[NSMenuItem]()
    func routeClipboard(to canvas:Canvas?){
        // Let AppKit use its normal responder chain in the profile editor.
        for item in clipboardCommands {item.target=canvas}
    }
    private var previous:Date=Date.distantPast
    static func profileDirectory(in support:URL)->URL {
        support.appendingPathComponent("Winvela",isDirectory:true)
    }
    var directory:String{
        #if PREVIEW
        return ProcessInfo.processInfo.environment["WINVELA_PREVIEW_HOME"]!
        #else
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        return Self.profileDirectory(in:support).path
        #endif
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        m=Model(directory:directory)
        m.app=self
        win=NSWindow(contentRect:NSRect(x:0,y:0,width:992,height:760),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        win.isReleasedWhenClosed=false
        win.delegate=self
        win.acceptsMouseMovedEvents=true
        win.tabbingMode = .disallowed
        win.toolbarStyle = .unified
        win.collectionBehavior.insert(.fullScreenPrimary)
        let side=NSSplitViewItem(sidebarWithViewController:NSHostingController(rootView:Sources(m:m)))
        side.minimumThickness=228
        side.maximumThickness=370
        side.preferredThicknessFraction=0.27
        side.canCollapse=true
        split.addSplitViewItem(side)
        let body=NSSplitViewItem(viewController:NSHostingController(rootView:Editor(m:m)))
        body.minimumThickness=470
        split.addSplitViewItem(body)
        bar=NSToolbar(identifier:"WinvelaToolbar")
        bar.displayMode = .iconOnly
        bar.delegate=self
        area=Workspace(model:m)
        menu()
        displayLibrary()
        #if !PREVIEW
        if !win.setFrameUsingName("WinvelaNative"){win.center()}
        #endif
        front(win)
        tick=Timer.scheduledTimer(withTimeInterval:0.8,repeats:true){_ in wakeUI()}
        observer=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] event in
            guard let self,let window=self.inputWindow,window.isKeyWindow,
                  let desktop=window.contentViewController as? Workspace else{return event}
            if desktop.expanded && event.keyCode==53 {desktop.toggleDrawer();return nil}
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains([.command,.shift]),
                  event.keyCode==11 else{return event}
            if !event.isARepeat {desktop.hotkey()}
            return nil
        }
        #if PREVIEW
        self.preview()
        #else
        NSApp.activate(ignoringOtherApps:true)
        if CommandLine.arguments.contains("--review-windows-app"){m.load(nil)}
        agents.start()
        updates.start()
        #endif
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app:NSApplication)->Bool {true}
    func applicationWillTerminate(_ notification:Notification){
        terminating=true
        agents.shutdown()
        for viewer in viewers.values {viewer.stop()}
        rememberManager()
        geometry.capture(win)
        for holder in windows.values {geometry.capture(holder.window)}
        #if PREVIEW
        UserDefaults.standard.removePersistentDomain(forName:WindowMemory.suite)
        #endif
        tick?.invalidate()
        if let observer {NSEvent.removeMonitor(observer)}
        for panel in sshPanels.values {panel.finish()}
        sshPanels.removeAll()
        _=m.call(["op":"shutdown"])
        updates.onQuit()
    }
    @objc func library(){
        if m.active != nil {displayLibrary()}
        front(win)
    }
    func displayLibrary(){
        geometry.capture(win)
        area.deactivate()
        m.active=nil
        let frame=win.frame
        win.styleMask.insert(.fullSizeContentView)
        win.title=L("connections")
        win.subtitle=""
        win.contentViewController=split
        win.toolbar=bar
        win.contentMinSize=NSSize(width:760,height:600)
        let restored=geometry.manager?.restore(near:win,minimum:win.contentMinSize)?.frame
        if geometry.normal(win) {win.setFrame(restored ?? frame,display:true)}
        refreshItem()
        win.makeFirstResponder(nil)
    }
    func initialSize(profile:String,separate:Bool)->[Int]{
        let placement=geometry.saved(profile,separate:separate)
        let saved=(separate || geometry.normal(win)) ? placement?.restore(near:win,minimum:SessionWindow.minimum):nil
        var size=NSWindow.contentRect(forFrameRect:saved?.frame ?? win.frame,styleMask:SessionWindow.style).size
        if !separate && area.pinned {size.height-=area.inset}
        return dimensions(size,saved?.scale ?? win.backingScaleFactor)
    }
    func showSession(_ id:UInt64){
        if let holder=windows[id] {front(holder.window);return}
        if m.active==id {front(win);return}
        if m.active==nil {rememberManager()} else {geometry.capture(win)}
        let frame=win.frame
        area.deactivate()
        if m.active==nil {
            win.toolbar=nil
            win.styleMask.remove(.fullSizeContentView)
            win.contentMinSize=SessionWindow.contentMinimum
            win.contentViewController=area
        }
        if geometry.normal(win) {
            let saved=geometry.saved(geometry.profiles[id],separate:false)
            win.setFrame(saved?.restore(near:win,minimum:SessionWindow.minimum)?.frame ?? frame,display:true)
        }
        m.active=id
        area.activate(id)
        front(win)
        pulse(force:true)
    }
    private func removeDesktop(_ id:UInt64){
        if let alert=verifying.removeValue(forKey:id) {
            alert.window.sheetParent?.endSheet(alert.window)
        }
        if m.active==id {displayLibrary()}
        discardWindow(id)
        sshPanels.removeValue(forKey:id)?.finish()
        m.rawInput.removeValue(forKey:id)
        geometry.profiles.removeValue(forKey:id)
    }
    func stop(_ id:UInt64) {
        guard id != 0 else{return}
        removeDesktop(id)
        _=m.call(["op":"disconnect","id":id])
        m.sessions.removeAll{$0.id==id}
        refreshItem()
    }
    func pulse(force:Bool=false){
        guard m != nil,!terminating,!updating,force || m.active != nil || !m.sessions.isEmpty || !windows.isEmpty else{return}
        updating=true
        defer{updating=false}
        let now=Date()
        if force || m.sessions.contains(where:{$0.state != "active"}) || now.timeIntervalSince(previous)>0.45 {
            previous=now
            let rows=m.call(["op":"poll"]).sessions ?? []
            let active=rows.filter{$0.state != "ended"}
            if m.sessions != active {m.sessions=active}
            for row in rows where row.state=="ended"{
                removeDesktop(row.id)
                if let msg=row.message,!msg.isEmpty {m.tell(msg,true,source:row.name)}
            }
            refreshItem()
            if settingsWindow?.isVisible == true {settingsWindow?.refresh()}
            for session in active {
                if session.kind.usesSSH && session.state=="active" && sshPanels[session.id]==nil {
                    sshPanels[session.id]=SSHWorkspace(session,model:m)
                }
                let parent=windows[session.id]?.window ?? (m.active==session.id ? win:nil)
                guard let parent,let desktop=parent.contentViewController as? Workspace,
                      desktop.canvas.id==session.id else{continue}
                if parent.title != session.name {parent.title=session.name}
                desktop.status(session)
                if session.state=="verify",verifying[session.id]==nil {verify(session,in:parent)}
            }
        }
        // Each visible desktop consumes its own dirty rectangles, including
        // when the manager shows the library or another window has focus.
        if m.active != nil && win.isVisible && !win.isMiniaturized {area.canvas.upload()}
        for holder in windows.values where holder.window.isVisible && !holder.window.isMiniaturized {
            holder.desktop.canvas.upload()
        }
        for panel in sshPanels.values {panel.drain()}
        if let canvas=inputCanvas {m.clipboard.sync(canvas)}
    }
    func answerCertificate(_ s:Connection,remember:Bool){
        guard let fp=s.fp else {stop(s.id);return}
        let result=m.call(["op":"answer","id":s.id,"fp":fp,"allow":true,"remember":remember])
        if let error=result.error {
            stop(s.id)
            m.tell(error,true,source:s.name)
        }else if remember {m.absorb(result)}
    }
    func certificateAlert(_ s:Connection)->NSAlert {
        let alert=NSAlert()
        alert.alertStyle = .warning
        let text=NSTextField(wrappingLabelWithString:"")
        text.font = .monospacedSystemFont(ofSize:12,weight:.regular)
        text.isSelectable=true
        text.lineBreakMode = .byCharWrapping
        text.frame=NSRect(x:0,y:0,width:370,height:s.previous==nil ? 56:124)
        alert.accessoryView=text
        alert.addButton(withTitle:L("cancel")).keyEquivalent="\u{1b}"
        alert.addButton(withTitle:L("trustOnce"))
        if s.current==true {alert.addButton(withTitle:L("rememberCert"))}
        translateCertificate(alert,s)
        return alert
    }
    func verify(_ s:Connection,in parent:NSWindow){
        guard let fp=s.fp else {stop(s.id);return}
        #if PREVIEW
        if s.kind.usesSSH && fp==ProcessInfo.processInfo.environment["WINVELA_TEST_SSH_FP"] {
            answerCertificate(s,remember:true)
            return
        }
        if !s.kind.usesSSH && fp.replacingOccurrences(of:":",with:"").lowercased()==ProcessInfo.processInfo.environment["TEST_CERT"]{
            answerCertificate(s,remember:false)
            return
        }
        #endif
        let alert=certificateAlert(s)
        verifying[s.id]=alert
        alert.beginSheetModal(for:parent){[weak self] action in
            guard let self,self.verifying.removeValue(forKey:s.id) != nil else{return}
            if action == .alertSecondButtonReturn {self.answerCertificate(s,remember:false)}
            else if action == .alertThirdButtonReturn && s.current==true {self.answerCertificate(s,remember:true)}
            else {self.stop(s.id)}
        }
    }
    @objc func create(){ library();m.select(PC()) }
    @objc func folder(){ library();m.folder() }
    @objc func fromWindows(){ library();m.load(nil) }
    @objc func files(){
        library()
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true
        panel.canChooseDirectories=false
        if let type=UTType(filenameExtension:"rdp"){panel.allowedContentTypes=[type]}
        panel.beginSheetModal(for:win){[weak self] result in if result == .OK {self?.m.load(panel.urls.map(\.path))}}
    }
    @objc func jump(_ item:NSMenuItem){showSession(UInt64(item.tag))}
    @objc func checkUpdates(){updates.check(manual:true)}
    @objc func search(){
        // A detached desktop can own the keyboard while the manager shows another PC.
        if let desktop=inputWindow?.contentViewController as? Workspace {
            if let terminal=desktop.secure?.console {terminal.findText();return}
            desktop.canvas.findInSession()
            return
        }
        guard inputWindow===win, win.contentViewController===split else{return}
        if split.splitViewItems[0].isCollapsed{split.splitViewItems[0].isCollapsed=false}
        func find(_ v:NSView)->NSSearchField?{
            if let field=v as? NSSearchField{return field}
            for child in v.subviews {if let s=find(child){return s}}
            return nil
        }
        if let field=find(split.view) {win.makeFirstResponder(field)}
    }
}

extension Application:NSMenuItemValidation{
    func validateMenuItem(_ item:NSMenuItem)->Bool{
        if item.action == #selector(checkUpdates) {
            item.title=updates.menuTitle
            return updates.canCheck && inputWindow?.attachedSheet == nil
        }
        if item.action == #selector(search) {
            let desktop=inputWindow?.contentViewController as? Workspace
            if desktop?.secure?.console != nil {item.title=L("search");return desktop?.expanded==false}
            item.title=desktop == nil ? L("findPC"):L("search")+" (Ctrl+F)"
            return desktop?.canvas.enabled ?? (inputWindow===win && win.contentViewController===split)
        }
        if item.action == #selector(moveCurrentSession) {
            let desktop=inputWindow?.contentViewController as? Workspace
            item.title=desktop?.separate==true ? L("moveIn"):L("moveOut")
            guard let desktop else{return false}
            return m.session(desktop.canvas.id)?.state=="active"
        }
        return true
    }
    @discardableResult
    func add(_ menu:NSMenu,_ title:String,_ action:Selector,_ key:String="",target:AnyObject?=nil)->NSMenuItem{
        let item=menu.addItem(withTitle:title,action:action,keyEquivalent:key)
        item.target=target ?? self
        return item
    }
    func translateCertificate(_ alert:NSAlert,_ session:Connection){
        let ssh=session.kind.usesSSH
        alert.messageText=ssh ? L(session.changed==true ? "sshChanged":"sshVerify") :
            L(session.changed==true ? "certChanged":"verifyCert")
        var lines=[session.address]
        if let cn=session.cn,!cn.isEmpty {lines.append(cn)}
        if session.current != true {lines.append(L("certDate"))}
        lines.append(L(ssh ? "sshHint":"certHint"))
        alert.informativeText=lines.joined(separator:"\n\n")
        func rows(_ fp:String)->String {
            let parts=fp.split(separator:":")
            return parts.prefix(16).joined(separator:":")+"\n"+parts.dropFirst(16).joined(separator:":")
        }
        var value=ssh ? (session.fp ?? "") : "SHA-256\n"+rows(session.fp ?? "")
        if let old=session.previous {
            value+="\n\n"+L("previousCert")+"\n"+(ssh ? old:rows(old))
        }
        (alert.accessoryView as? NSTextField)?.stringValue=value
        alert.buttons[0].title=L("cancel")
        alert.buttons[1].title=L("trustOnce")
        if alert.buttons.count==3 {alert.buttons[2].title=L(session.changed==true ? "replaceCert":"rememberCert")}
    }
    func applyLanguage(_ code:String){
        Language.shared.choose(code)
        settingsWindow?.localize()
        m.objectWillChange.send()
        menu()
        if inputWindow != nil {routeClipboard(to:inputCanvas)}
        if m.active==nil {win.title=L("connections")}
        for item in bar.items {
            switch item.itemIdentifier {
            case .create: item.label=L("newPC")
            case .folder: item.label=L("newFolder")
            case .transfer:
                item.label=L("import")
                (item as? NSMenuToolbarItem)?.menu=importChoices()
            case .live: item.label=L("sessions")
            default: continue
            }
            item.toolTip=item.label
            item.image?.accessibilityDescription=item.label
        }
        for (id,alert) in verifying {
            if let session=m.session(id){translateCertificate(alert,session)}
        }
        for panel in sshPanels.values {panel.files?.localize()}
        area.localize()
        for holder in windows.values {holder.desktop.localize()}
        pulse(force:true)
    }
    func menu(){
        clipboardCommands.removeAll()
        let main=NSMenu()
        func top(_ title:String)->NSMenu{
            let menu=NSMenu(title:title)
            let item=NSMenuItem()
            item.submenu=menu
            main.addItem(item)
            return menu
        }
        let app=top("Winvela")
        add(app,L("about"),#selector(NSApplication.orderFrontStandardAboutPanel(_:)),target:NSApp)
        add(app,updates.menuTitle,#selector(checkUpdates))
        agents.addStopCommand(to:app)
        app.addItem(.separator())
        add(app,L("settings")+"…",#selector(showSettings),",").keyEquivalentModifierMask = .command
        app.addItem(.separator())
        add(app,L("hideApp"),#selector(NSApplication.hide(_:)),"h",target:NSApp)
        add(app,L("quit"),#selector(NSApplication.terminate(_:)),"q",target:NSApp)
        let file=top(L("file"))
        add(file,L("newPC"),#selector(create),"n")
        add(file,L("newFolder")+"…",#selector(folder),"n").keyEquivalentModifierMask=[.command,.shift]
        file.addItem(.separator())
        add(file,L("raOpen")+"…",#selector(inspectInvitation))
        file.addItem(.separator())
        add(file,L("importWindows"),#selector(fromWindows))
        add(file,L("importRDP")+"…",#selector(files),"o")
        let edit=top(L("edit"))
        for (name,sel,key) in [(L("undo"),"undo:","z"),(L("cut"),"cut:","x"),(L("copy"),"copy:","c"),(L("paste"),"paste:","v"),(L("selectAll"),"selectAll:","a")]{
            let item=edit.addItem(withTitle:name,action:Selector(sel),keyEquivalent:key)
            if ["x","c","v"].contains(key){clipboardCommands.append(item)}
        }
        edit.addItem(.separator())
        clipboardCommands.append(edit.addItem(withTitle:L("typePaste"),action:#selector(Canvas.typeClipboard(_:)),keyEquivalent:""))
        let view=top(L("view"))
        add(view,L("connections"),#selector(library),"1")
        add(view,L("findPC"),#selector(search),"f")
        view.addItem(withTitle:L("fullScreen"),action:#selector(NSWindow.toggleFullScreen(_:)),keyEquivalent:"f").keyEquivalentModifierMask=[.control,.command]
        let window=top(L("window"))
        NSApp.windowsMenu=window
        add(window,L("moveOut"),#selector(moveCurrentSession),"O")
        window.addItem(.separator())
        window.addItem(withTitle:L("minimize"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        window.addItem(withTitle:L("close"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu=main
    }
    func toolbarDefaultItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier] {
        [.toggleSidebar,.sidebarTrackingSeparator,.flexibleSpace,.live,.transfer,.folder,.create]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier]{toolbarDefaultItemIdentifiers(toolbar)}
    func toolbar(_ toolbar:NSToolbar,itemForItemIdentifier id:NSToolbarItem.Identifier,willBeInsertedIntoToolbar flag:Bool)->NSToolbarItem?{
        let item:NSToolbarItem
        let icon:String
        switch id{
        case .create:
            item=NSToolbarItem(itemIdentifier:id);item.label=L("newPC");icon="plus";item.action=#selector(create)
        case .folder:
            item=NSToolbarItem(itemIdentifier:id);item.label=L("newFolder");icon="folder.badge.plus";item.action=#selector(folder)
        case .transfer:
            let button=NSMenuToolbarItem(itemIdentifier:id)
            button.menu=importChoices()
            item=button;item.label=L("import");icon="square.and.arrow.down"
        case .live:
            let button=NSMenuToolbarItem(itemIdentifier:id)
            item=button;item.label=L("sessions");icon="rectangle.on.rectangle"
            liveItem=button
            button.autovalidates=false
        default:return nil
        }
        item.image=NSImage(systemSymbolName:icon,accessibilityDescription:item.label)
        item.toolTip=item.label
        item.target=self
        return item
    }
    func importChoices()->NSMenu{
        let choices=NSMenu()
        add(choices,L("fromWindows"),#selector(fromWindows))
        add(choices,L("fromRDP")+"…",#selector(files))
        return choices
    }
    func refreshItem(){
        guard let item=liveItem as? NSMenuToolbarItem else{return}
        item.isEnabled = !m.sessions.isEmpty
        let list=NSMenu()
        let movable=NSMenu()
        for session in m.sessions {
            let row=add(list,session.name,#selector(jump(_:)))
            row.tag=Int(session.id)
            row.image=NSImage(systemSymbolName:windows[session.id]==nil ? "desktopcomputer":"macwindow",accessibilityDescription:nil)
            if windows[session.id]==nil && session.state=="active" {
                let move=add(movable,session.name,#selector(detachFromList(_:)))
                move.tag=Int(session.id)
            }
        }
        if !movable.items.isEmpty {
            list.addItem(.separator())
            let move=list.addItem(withTitle:L("moveOut"),action:nil,keyEquivalent:"")
            move.submenu=movable
        }
        item.menu=list
    }
}

@main
struct WinvelaApp {
    @MainActor static func main(){
        if CommandLine.arguments.count==2 && CommandLine.arguments[1]=="--mcp" {exit(vc_mcp_stdio())}
        #if !PREVIEW
        let args=CommandLine.arguments.dropFirst()
        if args.count==1, let flag=args.first,
           flag=="--check-keychain" || flag=="--authorize-keychain" {
            let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            let path=Application.profileDirectory(in:support).path
            exit(vc_check_keychain(path,flag=="--check-keychain" ? 1 : 0))
        }
        #endif
        let app=NSApplication.shared
        let controller=Application()
        app.setActivationPolicy(.regular)
        app.delegate=controller
        withExtendedLifetime(controller){app.run()}
    }
}
