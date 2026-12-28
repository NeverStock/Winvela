import AppKit

let scans:[UInt16:UInt32]=[
    0:30,1:31,2:32,3:33,4:35,5:34,6:44,7:45,8:46,9:47,10:86,11:48,12:16,13:17,14:18,15:19,
    16:21,17:20,18:2,19:3,20:4,21:5,22:7,23:6,24:13,25:10,26:8,27:12,28:9,29:11,30:27,31:24,
    32:22,33:26,34:23,35:25,36:28,37:38,38:36,39:40,40:37,41:39,42:43,43:51,44:53,45:49,
    46:50,47:52,48:15,49:57,50:41,51:14,53:1,65:83,67:55,69:78,71:69,75:309,76:284,78:74,
    81:13,82:82,83:79,84:80,85:81,86:75,87:76,88:77,89:71,91:72,92:73,96:63,97:64,98:65,
    99:61,100:66,101:67,103:87,109:68,111:88,114:338,115:327,116:329,117:339,118:62,119:335,
    120:60,121:337,122:59,123:331,124:333,125:336,126:328
]

extension Canvas{
    func send(_ kind:UInt32,_ code:UInt32=0,_ x:UInt32=0,_ y:UInt32=0){
        if id>0 {vc_input(model.core,id,kind,code,x,y)}
    }
    func focus(){if enabled {send(3)}}
    func releaseInput(){
        for key in keys {send(1,key)}
        for code in buttons {send(0,code,lastPoint.0,lastPoint.1)}
        keys.removeAll()
        buttons.removeAll()
        wheel=[0,0]
    }
    func chord(_ codes:[UInt32]){
        releaseInput()
        for key in codes {send(1,key,1)}
        for key in codes.reversed() {send(1,key)}
    }
    func modifiers(_ flags:NSEvent.ModifierFlags, mouse:Bool=false){
        let control=flags.contains(.control) || flags.contains(.command)
        for (key,down) in [(UInt32(29),control),(56,flags.contains(.option)),(42,flags.contains(.shift) && (control || mouse || raw))] {
            if down && keys.insert(key).inserted {send(1,key,1)}
            if !down && keys.remove(key) != nil {send(1,key)}
        }
    }
    override func flagsChanged(with event:NSEvent){if enabled {modifiers(event.modifierFlags,mouse:!buttons.isEmpty)}}
    override func keyDown(with event:NSEvent){
        guard enabled else{return}
        clipboard.cancelPaste(self)
        clipboard.menuKey(self,event)
        let flags=event.modifierFlags
        let command=flags.intersection([.control,.command,.shift,.option])
        if command == .control || command == .command {
            if event.keyCode==9 && (command == .command || (clipboard.enabled && clipboard.status>0)) {
                paste(nil)
                return
            }
            if event.keyCode==8 || event.keyCode==7 {clipboard.beginCopy(self)}
        }
        if !raw,flags.intersection([.control,.command,.option]).isEmpty,
           let text=event.characters,!text.isEmpty,text.unicodeScalars.allSatisfy({$0.value>=32 && $0.value != 127 && !(0xf700...0xf8ff).contains($0.value)}) {
            modifiers([])
            vc_text(model.core,id,text)
            return
        }
        guard let scan=scans[event.keyCode] else{return}
        modifiers(flags,mouse:true)
        keys.insert(scan)
        send(1,scan,1,event.isARepeat ? 1:0)
    }
    override func keyUp(with event:NSEvent){
        if let scan=scans[event.keyCode],keys.remove(scan) != nil {send(1,scan)}
    }
    @objc func paste(_ sender:Any?){
        guard enabled else{return}
        if !clipboard.enabled || model.session(id)?.kind == .vnc {chord([29,47]);return}
        releaseInput()
        clipboard.sync(self,force:true,paste:true)
    }
    @objc func typeClipboard(_ sender:Any?){
        if enabled,let value=clipboard.board.string(forType:.string) {
            releaseInput()
            vc_text(model.core,id,value)
        }
    }
    @objc func copy(_ sender:Any?){if enabled {clipboard.beginCopy(self);chord([29,46])}}
    @objc func cut(_ sender:Any?){if enabled {clipboard.beginCopy(self);chord([29,45])}}
    func findInSession(){
        guard enabled else{return}
        clipboard.cancelPaste(self)
        chord([29,33]) // Ctrl+F
    }
    @objc override func selectAll(_ sender:Any?){if enabled {chord([29,30])}}
    @objc func undo(_ sender:Any?){if enabled {chord([29,44])}}
    func pointer(_ event:NSEvent,_ mask:UInt32=0,_ down:Bool=false){
        guard enabled,let texture else{return}
        let image=fitRect(remoteSize,bounds)
        let p=convert(event.locationInWindow,from:nil)
        guard image.width>0,image.height>0,image.contains(p) || !buttons.isEmpty else{return}
        let x=UInt32(max(0,min(CGFloat(texture.width-1),(p.x-image.minX)*CGFloat(texture.width)/image.width)))
        let y=UInt32(max(0,min(CGFloat(texture.height-1),(p.y-image.minY)*CGFloat(texture.height)/image.height)))
        lastPoint=(x,y)
        if mask != 0{
            if down {clipboard.cancelPaste(self);buttons.insert(mask);window?.makeFirstResponder(self)}
            else if buttons.remove(mask)==nil{return}
            clipboard.pointerButton(self,button:mask,down:down)
            modifiers(event.modifierFlags,mouse:true)
        }
        send(0,mask==0 ? 0x800 : mask | (down ? 0x8000:0),x,y)
    }
    override func mouseDown(with e:NSEvent){pointer(e,0x1000,true)}
    override func mouseUp(with e:NSEvent){pointer(e,0x1000)}
    override func rightMouseDown(with e:NSEvent){pointer(e,0x2000,true)}
    override func rightMouseUp(with e:NSEvent){pointer(e,0x2000)}
    override func otherMouseDown(with e:NSEvent){pointer(e,0x4000,true)}
    override func otherMouseUp(with e:NSEvent){pointer(e,0x4000)}
    override func mouseDragged(with e:NSEvent){pointer(e)}
    override func rightMouseDragged(with e:NSEvent){pointer(e)}
    override func otherMouseDragged(with e:NSEvent){pointer(e)}
    override func mouseMoved(with e:NSEvent){
        guard let view=window?.contentView,view.hitTest(view.superview?.convert(e.locationInWindow,from:nil) ?? e.locationInWindow)===self else{return}
        pointer(e)
    }
    override func scrollWheel(with e:NSEvent){
        guard enabled,fitRect(remoteSize,bounds).contains(convert(e.locationInWindow,from:nil)) else{return}
        pointer(e)
        modifiers(e.modifierFlags,mouse:true)
        for (index,amount) in [e.scrollingDeltaY,-e.scrollingDeltaX].enumerated(){
            wheel[index]=max(-10,min(10,wheel[index]+amount/(e.hasPreciseScrollingDeltas ? 34:1)))
            while abs(wheel[index])>=1 {
                let positive=wheel[index]>0
                wheel[index] += positive ? -1:1
                send(0,(index==0 ? 0x200:0x400) | (positive ? 120:0x188),lastPoint.0,lastPoint.1)
            }
        }
    }
}
