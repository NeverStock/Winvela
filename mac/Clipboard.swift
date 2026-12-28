import AppKit

// Rust calls back synchronously on the caller's thread. Copy out the bytes
// before touching AppKit, which may re-enter the event loop.
private final class Received {
    var item:(UInt32,Data)?
}
private func receiveClipboard(_ target:UnsafeMutableRawPointer?,_ format:UInt32,
                              _ bytes:UnsafePointer<UInt8>?,_ length:UInt32){
    guard let target else{return}
    let box=Unmanaged<Received>.fromOpaque(target).takeUnretainedValue()
    box.item=(format,bytes.map{Data(bytes:$0,count:Int(length))} ?? Data())
}

@MainActor
final class SharedClipboard {
    #if PREVIEW
    let board=NSPasteboard.withUniqueName()
    var enabled=true
    #else
    let board=NSPasteboard.general
    var enabled=UserDefaults.standard.object(forKey:"SharedClipboard") as? Bool ?? true {
        didSet{UserDefaults.standard.set(enabled,forKey:"SharedClipboard")}
    }
    #endif
    let files=ClipboardFiles()
    // An agent cannot use remote Paste to fetch new Mac clipboard offers.
    // Do not change the user's persistent sharing preference.
    var agentSession: UInt64?
    func suspendForAgent(_ canvas:Canvas) {
        agentSession=canvas.id
        if session==canvas.id {reset(canvas)}
    }
    private var session:UInt64=0
    private var change=0
    private var remote=false
    private var published=false
    private var pending:TimeInterval?
    private var lastCheck:TimeInterval=0
    private var busy=false
    private var blurred=false
    private var copyUntil:TimeInterval=0
    // Windows draws its own menus. Only a subsequent local selection can
    // arm a transfer, never the right click or a remote announcement alone.
    private var contextUntil:TimeInterval=0
    private var menuSelection=false
    private(set) var status:Int32=0

    func reset(_ canvas:Canvas) {
        if session != 0 {
            _=vc_clipboard(canvas.model.core,session,0,nil,receiveClipboard)
        }
        files.clear()
        session=0
        contextUntil=0
        menuSelection=false
        remote=false
        published=false
        status=0
        pending=nil
        copyUntil=0
    }
    func cancelPaste(_ canvas:Canvas){
        if pending != nil && files.offering {cancelFiles(canvas)}
        pending=nil
    }
    private func cancelFiles(_ canvas:Canvas) {
        vc_publish(canvas.model.core,session,0,nil,0)
        files.clear()
        copyUntil=0
        published=false
        pending=nil
    }
    private func cancelMenu(){
        contextUntil=0
        if menuSelection {copyUntil=0;menuSelection=false}
    }
    func beginCopy(_ canvas:Canvas,fromMenu:Bool=false){
        cancelMenu()
        guard enabled, !blurred, canvas.enabled, canvas.id==session, session != 0 else{return}
        pending=nil
        // Drain earlier announcements and adopt local clipboard changes before
        // sending the key or click. Rust also fences off queued old offers.
        sync(canvas,force:true)
        guard status != 0, canvas.id==session, board.changeCount==change else{return}
        vc_clipboard_begin_copy(canvas.model.core,session)
        menuSelection=fromMenu
        copyUntil=ProcessInfo.processInfo.systemUptime+(fromMenu ? 3:5)
    }
    func pointerButton(_ canvas:Canvas,button:UInt32,down:Bool){
        guard enabled, !blurred, canvas.enabled, canvas.id==session, session != 0 else{return}
        let now=ProcessInfo.processInfo.systemUptime
        if button==0x2000 && !down {
            cancelMenu()
            contextUntil=now+30
        } else if down {
            if button==0x1000 && now<contextUntil {beginCopy(canvas,fromMenu:true)}
            else {cancelMenu()}
        }
    }
    func menuKey(_ canvas:Canvas,_ event:NSEvent){
        let now=ProcessInfo.processInfo.systemUptime
        if event.keyCode==109 && event.modifierFlags.contains(.shift) {
            cancelMenu()
            if enabled && !blurred && canvas.id==session {contextUntil=now+30}
        } else if (event.keyCode==36 || event.keyCode==76) && now<contextUntil {
            beginCopy(canvas,fromMenu:true)
        } else if ![123,124,125,126].contains(event.keyCode) {
            cancelMenu()
        }
    }
    func blur(_ canvas:Canvas){
        contextUntil=0
        blurred=true
        cancelPaste(canvas)
        // Allow a copy just initiated by the user to finish during Cmd-Tab.
        if !files.busy && copyUntil<=ProcessInfo.processInfo.systemUptime {pause(canvas)}
    }
    private func pause(_ canvas:Canvas){
        guard session != 0 else{return}
        _=vc_clipboard(canvas.model.core,session,0,nil,receiveClipboard)
        published=false
        if files.busy {files.clear()}
        status=0
    }
    func focus(_ canvas:Canvas){
        blurred=false
        sync(canvas,force:true)
    }
    private func local(explicit:Bool)->(UInt32,Data)? {
        let types=board.types ?? []
        if types.contains(.fileURL) {
            // File URLs and their contents are private until the user pastes.
            guard explicit,let paths=files.selection(board) else{return nil}
            return (fileListFormat,paths)
        }
        if !explicit && types.contains(where:{["org.nspasteboard.ConcealedType","org.nspasteboard.TransientType","org.nspasteboard.AutoGeneratedType"].contains($0.rawValue)}) {
            return nil
        }
        if types.contains(.string),let str=board.string(forType:.string),let bytes=ClipboardCodec.encode(str){
            return (13,bytes)
        }
        if let type=board.availableType(from:[.png,.tiff]),let data=board.data(forType:type),
           let dib=ClipboardCodec.dib(data){return (8,dib)}
        return nil
    }
    private func publish(_ canvas:Canvas,explicit:Bool)->Bool{
        let count=board.changeCount
        guard let (format,data)=local(explicit:explicit),let size=UInt32(exactly:data.count),board.changeCount==count else{
            vc_publish(canvas.model.core,session,0,nil,0)
            published=false
            if explicit && board.types?.contains(.fileURL)==true {files.show(canvas,L("filesFailed"))}
            return false
        }
        data.withUnsafeBytes { (p:UnsafeRawBufferPointer) in
            vc_publish(canvas.model.core,session,format,p.bindMemory(to:UInt8.self).baseAddress,size)
        }
        files.offering=format==fileListFormat
        published=true
        status=2
        return true
    }
    private func accept(_ format:UInt32,_ bytes:Data,_ canvas:Canvas) {
        guard format==fileListFormat || board.changeCount==change else{return}
        if format==fileListFormat {
            guard files.receive(bytes,canvas,board,change:change) else{return}
        } else if format==13,let text=ClipboardCodec.decode(bytes),board.changeCount==change {
            board.clearContents()
            board.setString(text,forType:.string)
        } else if format==8,let image=ClipboardCodec.image(bytes),let data=image.tiffRepresentation {
            guard board.changeCount==change else{return}
            board.clearContents()
            board.setData(data,forType:.tiff)
        } else{return}
        change=board.changeCount
        copyUntil=0
    }
    func sync(_ canvas:Canvas,force:Bool=false,paste:Bool=false){
        guard !busy else{return}
        guard enabled,canvas.enabled,canvas.id != 0,canvas.id != agentSession,canvas.model.session(canvas.id)?.kind == .rdp else{
            if session != 0 {reset(canvas)}
            return
        }
        busy=true
        defer{busy=false}
        let now=ProcessInfo.processInfo.systemUptime
        files.expire(board)
        if blurred && !files.busy && now>=copyUntil {
            if status != 0 {pause(canvas)}
            return
        }
        if session != canvas.id {
            reset(canvas)
            session=canvas.id
            // Don't broadcast the previous clipboard to a newly selected PC.
            change=board.changeCount
        }
        let box=Received()
        let copyRequested=now<copyUntil && board.changeCount==change
        let mode:Int32=copyRequested ? 2:(blurred ? 3:1)
        status=vc_clipboard(canvas.model.core,session,mode,Unmanaged.passUnretained(box).toOpaque(),receiveClipboard)
        var info=FileProgress()
        let state=vc_file_status(canvas.model.core,session,&info)
        // Enumerating a large selection is cancellable and can take much
        // longer than waiting for the actual format-list acknowledgement.
        if state==102 && pending != nil {pending=now+45}
        if mode==3 && status==0 && state==0 && box.item==nil {
            if board.changeCount != change {remote=false}
            pause(canvas)
            return
        }
        if state<0 {pending=nil;published=false;copyUntil=0}
        if state>0 && state != 102 {copyUntil=0}
        files.update(state,info,canvas){[weak self,weak canvas] in
            if let canvas {self?.cancelFiles(canvas)}
        }
        if !files.busy && !force && !paste && box.item==nil && pending==nil && now-lastCheck<0.16 {return}
        lastCheck=now
        let count=board.changeCount
        if count != change {
            cancelMenu()
            if files.busy {cancelFiles(canvas)}
            if let (format,data)=box.item, format==fileListFormat {
                _=files.receive(data,canvas,board,change:change)
            }
            pending=nil
            remote=false
            copyUntil=0
            if blurred {pause(canvas);return}
            if status != 0 {
                change=count
                _=publish(canvas,explicit:paste)
            }
        } else if let (format,data)=box.item {
            pending=nil
            remote=true
            published=false
            files.offering=false
            if !blurred || copyRequested || format==fileListFormat {accept(format,data,canvas)}
        }
        if blurred {
            if !files.busy && now>=copyUntil {pause(canvas)}
            return
        }
        if paste {
            if remote {canvas.chord([29,47]);return}
            guard status != 0 else{
                if board.types?.contains(.fileURL)==true {files.show(canvas,L("filesBlocked"))}
                else {NSSound.beep()}
                return
            }
            if !published || status<0 {
                guard publish(canvas,explicit:true) else{NSSound.beep();return}
            }
            pending=now+(files.offering ? 45:3)
        }
        guard let deadline=pending else{return}
        if now>deadline || status<0 || status==0 {
            pending=nil
            if files.offering {cancelFiles(canvas);files.show(canvas,L("filesFailed"))}
            NSSound.beep()
        } else if status==3 {
            pending=nil
            canvas.chord([29,47])
        }
    }
}
