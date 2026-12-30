import AppKit
import SwiftUI

// The runtime chooses the glass material, its highlights, contrast and accessibility behaviour.
@MainActor
func material(_ content:NSView,_ radius:CGFloat,interactive:Bool=true)->NSView {
    if #available(macOS 26.0,*) {
        let glass=NSGlassEffectView()
        glass.cornerRadius=radius
        glass.style = .regular
        glass.contentView=content
        #if WINVELA_SDK_27_OR_NEWER
        if #available(macOS 27.0,*){glass.effectIsInteractive=interactive}
        #endif
        return glass
    }
    let panel=NSVisualEffectView()
    panel.blendingMode = .withinWindow
    panel.material = .popover
    panel.state = .active
    panel.wantsLayer=true
    panel.layer?.cornerRadius=radius
    panel.layer?.masksToBounds=true
    panel.addSubview(content)
    content.frame=panel.bounds
    content.autoresizingMask = [.width,.height]
    return panel
}

final class TopLeftView:NSView {override var isFlipped:Bool{true}}

private extension NSButton {
    func trackSessionHover(){
        addTrackingArea(NSTrackingArea(rect:.zero,
            options:[.mouseEnteredAndExited,.activeInActiveApp,.inVisibleRect],
            owner:self,userInfo:nil))
    }
    func drawSessionHover(){
        let contrast=NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        NSColor.labelColor.withAlphaComponent(contrast ? 0.25:0.15).setFill()
        let rect=hoverRect, radius=rect.height/2
        NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius).fill()
    }
}

extension NSButton {
    // SF Symbols have different alignment insets. Center the highlight on
    // the control and keep icon backgrounds circular regardless of the glyph.
    var hoverRect:NSRect {
        let height=min(30,bounds.height,bounds.width)
        let width=title.isEmpty && !(self is NSPopUpButton) ? height:bounds.width
        return NSRect(x:bounds.midX-width/2,y:bounds.midY-height/2,width:width,height:height)
    }
}

// Keep the native button's image, tint, keyboard behaviour and accessibility.
// Draw just the hover background, behind AppKit's normal content.
final class SessionBarButton:NSButton {
    private var pointerInside=false {
        didSet {if oldValue != pointerInside {needsDisplay=true}}
    }
    var showsHover:Bool {pointerInside && isEnabled && !isHiddenOrHasHiddenAncestor}

    override init(frame:NSRect){
        super.init(frame:frame)
        trackSessionHover()
    }
    required init?(coder:NSCoder){fatalError()}
    override var intrinsicContentSize:NSSize {
        let font=font ?? NSFont.systemFont(ofSize:13,weight:.medium)
        let width=ceil((title as NSString).size(withAttributes:[.font:font]).width)
        return NSSize(width:title.isEmpty ? 30:max(44,width+18),height:30)
    }
    override func mouseEntered(with event:NSEvent){
        super.mouseEntered(with:event)
        pointerInside=true
    }
    override func mouseExited(with event:NSEvent){
        super.mouseExited(with:event)
        pointerInside=false
    }
    override func viewDidHide(){
        super.viewDidHide()
        pointerInside=false
    }
    override func viewDidMoveToWindow(){
        super.viewDidMoveToWindow()
        pointerInside=false
    }
    override func draw(_ dirtyRect:NSRect){
        if showsHover {drawSessionHover()}
        super.draw(dirtyRect)
    }
}

// A native pull-down keeps the keyboard icon and disclosure arrow visible.
// AppKit uses the first menu item as its face, outside the list of choices.
final class InputModeButton:NSPopUpButton {
    private let face=NSMenuItem()
    private let mac=NSMenuItem()
    private let remote=NSMenuItem()
    private var raw=false
    private var pointerInside=false {
        didSet {if oldValue != pointerInside {needsDisplay=true}}
    }
    var showsHover:Bool {pointerInside && isEnabled && !isHiddenOrHasHiddenAncestor}
    override func mouseEntered(with event:NSEvent){super.mouseEntered(with:event);pointerInside=true}
    override func mouseExited(with event:NSEvent){super.mouseExited(with:event);pointerInside=false}
    override func viewDidHide(){super.viewDidHide();pointerInside=false}
    override func viewDidMoveToWindow(){super.viewDidMoveToWindow();pointerInside=false}
    override func draw(_ dirtyRect:NSRect){
        if showsHover {drawSessionHover()}
        super.draw(dirtyRect)
    }
    override var intrinsicContentSize:NSSize {NSSize(width:44,height:30)}

    init(target:Workspace, action:Selector){
        super.init(frame:.zero,pullsDown:true)
        trackSessionHover()
        bezelStyle = .accessoryBarAction
        isBordered=false
        font = .systemFont(ofSize:13,weight:.medium)
        contentTintColor = .labelColor
        alignment = .center
        setContentCompressionResistancePriority(.required,for:.horizontal)
        setContentHuggingPriority(.defaultHigh,for:.horizontal)
        heightAnchor.constraint(equalToConstant:30).isActive=true
        autoenablesItems=false
        (cell as? NSPopUpButtonCell)?.altersStateOfSelectedItem=false
        face.title=""
        face.image=NSImage(systemSymbolName:"keyboard",accessibilityDescription:nil)
        imagePosition = .imageOnly
        mac.image=NSImage(systemSymbolName:"laptopcomputer",accessibilityDescription:nil)
        remote.image=NSImage(systemSymbolName:"desktopcomputer",accessibilityDescription:nil)
        for choice in [mac,remote] {
            choice.target=target
            choice.action=action
        }
        menu?.addItem(face)
        menu?.addItem(mac)
        menu?.addItem(remote)
        configure(raw:false,vnc:false)
    }
    required init?(coder:NSCoder){fatalError()}

    func configure(raw:Bool,vnc:Bool){
        mac.title=L("textMode")
        remote.title=L(vnc ? "vncKeyMode":"keyMode")
        mac.toolTip=L("textModeHint")
        remote.toolTip=L("keyModeHint")
        if #available(macOS 14.4,*) {
            mac.subtitle=mac.toolTip
            remote.subtitle=remote.toolTip
        }
        menu?.title=L("inputMode")
        setAccessibilityLabel(L("inputMode"))
        selectMode(raw:raw)
    }
    func isRemote(_ item:NSMenuItem)->Bool {item===remote}
    var selectedMode:NSMenuItem {raw ? remote:mac}
    func selectMode(raw:Bool) {
        self.raw=raw
        mac.state=raw ? .off:.on
        remote.state=raw ? .on:.off
        synchronizeTitleAndSelectedItem()
        let help=selectedMode.toolTip ?? ""
        toolTip=L("inputMode")+" — "+selectedMode.title+"\n"+help
        setAccessibilityValue(selectedMode.title)
        setAccessibilityHelp(help)
    }
}

final class FloatControl:NSButton {
    weak var workspace:Workspace?
    private var start:CGPoint?
    private var anchor=CGPoint.zero
    private var moved=false
    override var mouseDownCanMoveWindow:Bool {false}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
    override func mouseDown(with event:NSEvent){
        guard let w=workspace else{return}
        start=w.view.convert(event.locationInWindow,from:nil)
        anchor=w.bubble.frame.origin
        highlight(true)
        moved=false
    }
    override func mouseDragged(with event:NSEvent){
        guard let start,let w=workspace else{return}
        let p=w.view.convert(event.locationInWindow,from:nil)
        let dx=p.x-start.x, dy=p.y-start.y
        if hypot(dx,dy)>=4 {moved=true}
        if moved {w.move(to:CGPoint(x:anchor.x+dx,y:anchor.y+dy))}
    }
    override func mouseUp(with event:NSEvent){
        guard start != nil,let w=workspace else{return}
        mouseDragged(with:event)
        start=nil
        highlight(false)
        if moved {w.model.savePoint(w.model.position)}
        else {w.openPanel()}
    }
    override func scrollWheel(with event:NSEvent){}
}

struct Switcher: View {
    @ObservedObject var m:Model
    weak var workspace:Workspace?
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text(L("sessions")).font(.title3.bold())
                Spacer()
                Button(action:{workspace?.toggleDrawer()}){Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}
                    .help(L("close")).buttonStyle(.plain)
            }
            Button(action:{workspace?.toggleDrawer();m.app?.library()}){
                Label(L("connections"),systemImage:"desktopcomputer").frame(maxWidth:.infinity)
            }.controlSize(.large)
            Divider()
            ScrollView{
                VStack(spacing:6){
                    ForEach(m.sessions){session in
                        let separate=m.app?.windows[session.id] != nil
                        let selected=session.id==workspace?.canvas.id
                        HStack(spacing:6){
                            Button(action:{workspace?.toggleDrawer();m.app?.showSession(session.id)}){
                                HStack(spacing:9){
                                    Image(systemName:separate ? "macwindow":"display").font(.title3)
                                    VStack(alignment:.leading,spacing:3){
                                        Text(session.name).fontWeight(.medium).lineLimit(1)
                                        Text(session.status).font(.caption).opacity(0.8)
                                    }
                                    Spacer(minLength:0)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Button(action:{
                                workspace?.toggleDrawer()
                                m.app?.moveSession(session.id)
                            }){
                                Image(systemName:separate ? "arrow.down.backward.square":"arrow.up.forward.square")
                                    .frame(width:24,height:24).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .disabled(session.state != "active")
                                .help(separate ? L("moveIn"):L("moveOut"))
                                .accessibilityLabel(L(separate ? "moveIn":"moveOut")+" "+session.name)
                            Button(action:{m.app?.stop(session.id)}){Image(systemName:"xmark").font(.caption.bold()).padding(5)}
                                .buttonStyle(.plain).help(L("disconnect")+" "+session.name)
                        }
                        .padding(10).background(selected ? Color.accentColor : Color.clear,in:RoundedRectangle(cornerRadius:12))
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .help(session.address)
                    }
                }
            }
        }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
final class Backdrop:NSView{
    weak var workspace:Workspace?
    override func mouseDown(with event:NSEvent){workspace?.toggleDrawer()}
    override func rightMouseDown(with event:NSEvent){workspace?.toggleDrawer()}
    override func scrollWheel(with event:NSEvent){}
}

@MainActor
final class Workspace:NSViewController{
    unowned let model:Model
    let canvas:Canvas
    private let fileBackground=NSVisualEffectView()
    let bubbleControl=FloatControl()
    var bubble:NSView!
    var controls:NSView!
    var drawer:NSView!
    let backdrop=Backdrop()
    let stack=NSStackView()
    let name=NSTextField(labelWithString:"")
    let info=NSTextField(labelWithString:"")
    private var captions=[(SessionBarButton,String,String)]()
    lazy var textMode=InputModeButton(target:self,action:#selector(chooseInputMode(_:)))
    let typingButton=SessionBarButton()
    let winKey=SessionBarButton()
    let attention=SessionBarButton()
    private(set) var secure:SSHWorkspace?
    let pin=SessionBarButton()
    let waitLabel=NSTextField(labelWithString:L("connecting"))
    let spinner=NSProgressIndicator()
    var waiting:NSStackView!
    var pinned=false
    var showing=false
    var expanded=false
    private var ready=false
    private var previousFrames:UInt64=0
    private var previousTime=Date()
    let separate:Bool
    let moveButton=SessionBarButton()
    let speaker=SessionBarButton()
    let microphone=SessionBarButton()
    let hideButton=SessionBarButton()
    var pendingMic:UInt64?
    private var lastAudio:Int?
    let inset:CGFloat=56
    init(model:Model,separate:Bool=false){
        self.separate=separate
        self.model=model
        self.canvas=Canvas(model)
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder){fatalError()}
    func button(_ title:String,_ symbol:String?,_ tip:String,_ action:Selector,_ custom:SessionBarButton?=nil)->SessionBarButton{
        let b=custom ?? SessionBarButton()
        captions.append((b,title,tip))
        b.title=caption(title)
        if let symbol {
            b.image=NSImage(systemSymbolName:symbol,accessibilityDescription:L(tip))
            b.imagePosition = .imageOnly
        }else{b.imagePosition = .noImage}
        b.target=self
        b.action=action
        b.toolTip=L(tip)
        b.setAccessibilityLabel(L(tip))
        b.isBordered=false
        b.bezelStyle = .accessoryBarAction
        b.contentTintColor = .labelColor
        b.font = .systemFont(ofSize:13,weight:.medium)
        b.setContentCompressionResistancePriority(.required,for:.horizontal)
        b.setContentHuggingPriority(.defaultHigh,for:.horizontal)
        b.heightAnchor.constraint(equalToConstant:30).isActive=true
        if title=="cancel" {b.widthAnchor.constraint(greaterThanOrEqualToConstant:124).isActive=true}
        return b
    }
    override func loadView(){
        view=TopLeftView(frame:NSRect(x:0,y:0,width:900,height:640))
        view.wantsLayer=true
        view.layer?.backgroundColor=NSColor.black.cgColor
        fileBackground.material = .windowBackground
        fileBackground.blendingMode = .withinWindow
        fileBackground.isHidden=true
        fileBackground.frame=view.bounds
        fileBackground.autoresizingMask=[.width,.height]
        view.addSubview(fileBackground)
        view.addSubview(canvas)
        spinner.style = .spinning
        spinner.controlSize = .regular
        waitLabel.textColor = .white
        waitLabel.font = .systemFont(ofSize:17,weight:.medium)
        waitLabel.alignment = .center
        waiting=NSStackView(views:[spinner,waitLabel,button("cancel",nil,"cancelConnect",#selector(stop))])
        waiting.appearance=NSAppearance(named:.darkAqua)
        waiting.orientation = .vertical
        waiting.alignment = .centerX
        waiting.spacing=14
        waiting.translatesAutoresizingMaskIntoConstraints=false
        view.addSubview(waiting)
        NSLayoutConstraint.activate([
            waiting.centerXAnchor.constraint(equalTo:view.centerXAnchor),
            waiting.centerYAnchor.constraint(equalTo:view.centerYAnchor)
        ])
        bubbleControl.workspace=self
        bubbleControl.target=self
        bubbleControl.action=#selector(openPanel)
        bubbleControl.title=""
        bubbleControl.isBordered=false
        bubbleControl.imagePosition = .imageOnly
        bubbleControl.image=NSImage(systemSymbolName:"rectangle.topthird.inset.filled",accessibilityDescription:L("showBar")) ?? NSImage(systemSymbolName:"menubar.rectangle",accessibilityDescription:L("showBar"))
        bubbleControl.contentTintColor = .labelColor
        bubbleControl.symbolConfiguration=NSImage.SymbolConfiguration(pointSize:18,weight:.medium)
        bubbleControl.toolTip=L("dragBar")
        bubbleControl.setAccessibilityLabel(L("showBar"))
        bubble=material(bubbleControl,22)
        view.addSubview(bubble)
        name.font = .systemFont(ofSize:13,weight:.semibold)
        info.font = .systemFont(ofSize:11)
        info.textColor = .secondaryLabelColor
        for label in [name,info] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
            label.setContentHuggingPriority(.defaultLow,for:.horizontal)
        }
        let labels=NSStackView(views:[name,info])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing=1
        labels.setContentHuggingPriority(.defaultLow,for:.horizontal)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing=6
        stack.edgeInsets=NSEdgeInsets(top:5,left:9,bottom:5,right:15)
        stack.distribution = .fill
        let items:[NSView]=[
            button("","sidebar.left","switcher",#selector(toggleDrawer)),
            labels,
            button("Win",nil,"startMenu",#selector(startMenu),winKey),
            button("Ctrl Alt Del",nil,"ctrlAltDel",#selector(secureAttention),attention),
            textMode,
            button("","keyboard.fill","disableTypingPreview",#selector(toggleTypingPreview),typingButton),
            button("","speaker.slash","enableSound",#selector(toggleSpeaker),speaker),
            button("","mic.slash","enableMic",#selector(toggleMicrophone),microphone),
            button("",separate ? "arrow.down.backward.square":"arrow.up.forward.square",
                   separate ? "moveIn":"moveOut",#selector(moveSession),moveButton),
            button("","arrow.up.left.and.arrow.down.right","toggleFull",#selector(fullScreen)),
            button("","power","disconnect",#selector(stop)),
            button("","pin","pin",#selector(togglePin),pin),
            button("hide",nil,"hideBar",#selector(hidePanel),hideButton)]
        for item in items {stack.addArrangedSubview(item);stack.setVisibilityPriority(.mustHold,for:item)}
        typingButton.isHidden=true
        controls=material(stack,22)
        view.addSubview(controls)
        backdrop.workspace=self
        view.addSubview(backdrop)
        let list=NSHostingView(rootView:Switcher(m:model,workspace:self))
        list.sizingOptions=[]
        drawer=material(list,22,interactive:false)
        view.addSubview(drawer)
    }
    private func caption(_ key:String)->String{
        if key.isEmpty || key=="Win" || key=="Ctrl Alt Del" {return key}
        return L(key)
    }
    func localize(){
        guard isViewLoaded else{return}
        for (button,title,tip) in captions {
            button.title=caption(title)
            button.toolTip=L(tip)
            button.setAccessibilityLabel(L(tip))
        }
        bubbleControl.toolTip=L("dragBar")
        bubbleControl.setAccessibilityLabel(L("showBar"))
        waitLabel.stringValue=model.session(canvas.id)?.status ?? L("connecting")
        textMode.configure(raw:canvas.raw,vnc:model.session(canvas.id)?.kind == .vnc)
        updatePin()
        updateTypingPreview()
        updateAudio(force:true)
    }
    private func updatePin(){
        let title=L(pinned ? "unpin":"pin")
        pin.image=NSImage(systemSymbolName:pinned ? "pin.fill":"pin",accessibilityDescription:title)
        pin.contentTintColor=pinned ? .controlAccentColor:nil
        pin.toolTip=title+" (⇧⌘B)"
        pin.setAccessibilityLabel(title)
    }
    func activate(_ id:UInt64){
        _=view
        textMode.menu?.cancelTrackingWithoutAnimation()
        ready=false
        canvas.reset(id)
        canvas.raw=model.rawInput[id] ?? false
        textMode.configure(raw:canvas.raw,vnc:model.session(id)?.kind == .vnc)
        previousFrames=0
        previousTime=Date()
        showing=pinned
        expanded=false
        refresh()
        canvas.resized()
    }
    func deactivate(){
        guard isViewLoaded else{return}
        textMode.menu?.cancelTrackingWithoutAnimation()
        ready=false
        expanded=false
        secure?.view.removeFromSuperview()
        secure=nil
        fileBackground.isHidden=true
        controls.appearance=nil
        view.layer?.backgroundColor=NSColor.black.cgColor
        canvas.isHidden=false
        canvas.reset(0)
        spinner.stopAnimation(nil)
    }
    func status(_ s:Connection){
        let active=s.state=="active"
        if s.kind.usesSSH && active && secure==nil,let panel=model.app?.sshPanels[s.id] {
            secure=panel
            fileBackground.isHidden=s.kind != .sftp
            if let console=panel.console {
                controls.appearance=NSAppearance(named:.darkAqua)
                view.layer?.backgroundColor=console.layer?.backgroundColor
            }
            canvas.isHidden=true
            showing=true
            view.addSubview(panel.view,positioned:.below,relativeTo:waiting)
        }
        name.stringValue=s.name
        waitLabel.stringValue=s.status
        let now=Date(),elapsed=max(0.01,now.timeIntervalSince(previousTime))
        let fps=Int(Double(s.frames &- previousFrames)/elapsed)
        previousTime=now
        previousFrames=s.frames
        let delay=s.rtt>0 ? "RTT \(s.rtt) \(L("milliseconds"))":"\(fps) \(L("rate"))"
        let size=canvas.remoteSize
        let short=s.kind.usesSSH ? [s.transport,s.address]:[s.transport,delay]
        var fields=short
        if size.width>0 {fields.append("\(Int(size.width)) × \(Int(size.height))")}
        if s.kind == .rdp {fields.append("\(s.scale)%")}
        let details=fields.joined(separator:"    ")
        // Drop whole fields rather than truncating a translated unit or number.
        let room=info.superview?.bounds.width ?? 0
        let compact=s.kind.usesSSH ? s.transport : s.transport.replacingOccurrences(of:" + ",with:"+")+"  "+delay
        let options=[details,short.joined(separator:"   "),compact]
        info.stringValue=options.first{($0 as NSString).size(withAttributes:[.font:info.font!]).width+3 <= room} ?? s.transport
        info.toolTip=s.address+"\n"+details
        name.toolTip=s.name+"\n"+s.address
        if active != ready || winKey.isHidden != s.kind.usesSSH {
            ready=active
            textMode.configure(raw:canvas.raw,vnc:s.kind == .vnc)
            refresh()
            canvas.resized()
        }
        updateAudio()
    }
    func refresh(){
        let panel=showing || !ready
        let native=secure != nil || model.session(canvas.id)?.kind.usesSSH == true
        for button in [winKey,attention,textMode] {
            button.isEnabled=ready && !native
            button.isHidden=native
        }
        pin.isHidden=native
        moveButton.isEnabled=ready
        updateTypingPreview()
        updateAudio(force:true)
        if ready {spinner.stopAnimation(nil)}else{spinner.startAnimation(nil)}
        waiting.isHidden=ready
        bubble.isHidden=panel || expanded
        controls.isHidden = !panel
        backdrop.isHidden = !expanded
        drawer.isHidden = !expanded
        canvas.enabled=ready && !expanded && !native
        if !canvas.enabled {canvas.releaseInput()}
        updatePin()
        resize()
        if let secure {
            if expanded {view.window?.makeFirstResponder(nil)} else {secure.focus()}
        } else {view.window?.makeFirstResponder(canvas)}
    }
    func move(to origin:CGPoint){
        let w=max(1,view.bounds.width-62),h=max(1,view.bounds.height-62)
        model.position=CGPoint(x:min(1,max(0,(origin.x-9)/w)),y:min(1,max(0,(origin.y-9)/h)))
        placeButton()
    }
    func placeButton(){
        let b=view.bounds
        bubble.frame=CGRect(x:round(9+model.position.x*max(0,b.width-62)),y:round(9+model.position.y*max(0,b.height-62)),width:44,height:44)
    }
    override func viewDidAppear(){super.viewDidAppear();resize();canvas.resized()}
    func resize(){
        guard isViewLoaded,drawer != nil else{return}
        let b=view.bounds
        let top:CGFloat=(secure == nil ? pinned:showing) ? inset:0
        let frame=CGRect(x:0,y:top,width:b.width,height:max(1,b.height-top))
        if let secure {secure.view.frame=frame} else {canvas.frame=frame}
        placeButton()
        stack.spacing=b.width<760 ? 2:6
        let w=min(b.width-20,940)
        controls.frame=CGRect(x:round((b.width-w)/2),y:6,width:max(1,w),height:44)
        backdrop.frame=b
        drawer.frame=CGRect(x:10,y:10,width:min(326,b.width-20),height:max(1,b.height-20))
    }
    private func updateTypingPreview(){
        guard ready,let preview=secure?.console?.typingPreview else {typingButton.isHidden=true;return}
        let on=preview.enabled
        let action=L(on ? "disableTypingPreview":"enableTypingPreview")
        typingButton.isHidden=false
        typingButton.image=NSImage(systemSymbolName:on ? "keyboard.fill":"keyboard",accessibilityDescription:action)
        typingButton.contentTintColor=on ? .controlAccentColor:.labelColor
        typingButton.toolTip=action
        typingButton.setAccessibilityLabel(action)
    }
    @objc func toggleTypingPreview(){
        guard let console=secure?.console else{return}
        console.typingPreview.enabled.toggle()
        updateTypingPreview()
        console.focus()
    }
    // Each button follows the current session, including moves between windows.
    // Lower two bits are live choices, the next two reflect login capabilities.
    func updateAudio(force:Bool=false){
        let session=model.session(canvas.id)
        let hide=session.map{$0.kind != .rdp} ?? false
        if speaker.isHidden != hide {
            speaker.isHidden=hide
            microphone.isHidden=hide
        }
        let audio=ready ? session?.audio ?? 0 : 0
        if !force && lastAudio==audio {return}
        lastAudio=audio
        for (button,bit) in [(speaker,1),(microphone,2)] {
            let input=bit==2
            let on=audio & bit != 0
            let available=audio & (bit<<2) != 0
            let failed=audio & (bit<<4) != 0
            let action=input ? L(on ? "disableMic":"enableMic"):L(on ? "disableSound":"enableSound")
            let icon=input ? (on ? "mic.fill":"mic.slash"):(on ? "speaker.wave.2.fill":"speaker.slash")
            let info=failed ? L("audioFailed"):(available ? action:L("audioReconnect"))
            button.image=NSImage(systemSymbolName:failed ? "exclamationmark.triangle":icon,accessibilityDescription:action)
            button.contentTintColor=failed || (input && on) ? .systemOrange:(on ? .controlAccentColor:.labelColor)
            button.isEnabled=available && (!input || pendingMic == nil)
            button.toolTip=info
            button.setAccessibilityLabel(action)
            button.setAccessibilityHelp(info)
        }
    }
    private func changeAudio(_ id:UInt64,input:Bool,on:Bool){
        guard canvas.id==id,ready,model.session(id)?.state=="active",model.app?.terminating != true else{return}
        let response=model.call(["op":"audio","id":id,"channel":input ? "mic":"speaker",
                                 "enabled":on,"allowMicrophone":input && on])
        if let error=response.error {model.tell(error,true)}
        model.app?.pulse(force:true)
        view.window?.makeFirstResponder(canvas)
    }
    @objc func toggleSpeaker(){
        guard let s=model.session(canvas.id),s.audio & 4 != 0 else{return}
        changeAudio(s.id,input:false,on:s.audio & 1 == 0)
    }
    @objc func toggleMicrophone(){
        guard let s=model.session(canvas.id),s.audio & 8 != 0,pendingMic==nil else{return}
        if s.audio & 2 != 0 {changeAudio(s.id,input:true,on:false);return}
        switch Microphone.current(true) {
        case .disabled: return
        case .allowed: changeAudio(s.id,input:true,on:true)
        case .denied: Microphone.liveDenied()
        case .ask:
            pendingMic=s.id
            updateAudio(force:true)
            Task { @MainActor [weak self] in
                let allowed=await Microphone.request()
                guard let self else{return}
                self.pendingMic=nil
                self.updateAudio(force:true)
                guard self.canvas.id==s.id,self.view.window?.isVisible==true,
                      self.view.window?.contentViewController===self,
                      self.model.session(s.id)?.state=="active",self.model.app?.terminating != true else{return}
                if allowed {self.changeAudio(s.id,input:true,on:true)}
                else {Microphone.liveDenied()}
            }
        }
    }
    @objc func openPanel(){showing=true;refresh()}
    @objc func hidePanel(){if secure==nil {pinned=false};showing=false;refresh()}
    @objc func togglePin(){pinned.toggle();showing=true;refresh()}
    func hotkey(){
        if secure != nil {showing.toggle();refresh();return}
        if pinned {hidePanel()}else{togglePin()}
    }
    @objc func startMenu(){if ready{canvas.chord([0x15b])}}
    @objc func secureAttention(){if ready{canvas.chord([29,56,0x153])}}
    @objc private func chooseInputMode(_ item:NSMenuItem){
        guard ready,canvas.enabled,item.menu===textMode.menu else{return}
        let raw=textMode.isRemote(item)
        if raw != canvas.raw {
            canvas.releaseInput()
            canvas.raw=raw
            model.rawInput[canvas.id]=raw
        }
        textMode.selectMode(raw:raw)
        view.window?.makeFirstResponder(canvas)
    }
    @objc func fullScreen(){view.window?.toggleFullScreen(nil)}
    @objc func moveSession(){model.app?.moveSession(canvas.id)}
    @objc func stop(){model.app?.stop(canvas.id)}
    @objc func toggleDrawer(){
        expanded.toggle()
        refresh()
        if expanded && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let anim=CABasicAnimation(keyPath:"transform.translation.x")
            anim.fromValue = -340
            anim.toValue = 0
            anim.duration=0.18
            anim.timingFunction=CAMediaTimingFunction(name:.easeOut)
            drawer.layer?.add(anim,forKey:"open")
        }
    }
}
