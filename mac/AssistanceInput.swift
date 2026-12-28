import SwiftUI

// The overlay exists only for a single approved grant. It covers the fitted
// image exactly, leaving the toolbar and letterbox margins local.
struct AssistanceSurface:NSViewRepresentable {
    let viewer:AssistanceViewer
    let grant:UInt64
    func makeNSView(context:Context)->AssistanceInput {
        let view=AssistanceInput(frame:.zero)
        view.viewer=viewer
        view.grant=grant
        viewer.input=view
        return view
    }
    func updateNSView(_ nsView:AssistanceInput,context:Context){}
}

final class AssistanceInput:NSView {
    weak var viewer:AssistanceViewer?
    var grant:UInt64=0
    private var keys=Set<UInt32>()
    private var buttons=Set<UInt32>()
    private var point:(UInt32,UInt32)=(0,0)
    private var wheel=[0.0,0.0]
    override var acceptsFirstResponder:Bool {true}
    override var isFlipped:Bool {true}
    override func viewDidMoveToWindow(){
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }
    override func resignFirstResponder()->Bool {releaseHeld();return true}
    private var enabled:Bool {
        window?.isKeyWindow==true && NSApp.isActive && viewer?.stamp==grant
    }
    private func send(_ kind:UInt32,_ code:UInt32,_ x:UInt32,_ y:UInt32) {
        viewer?.send(grant,kind,code,x,y)
    }
    func releaseHeld() {
        for key in keys {send(1,key,0,0)}
        for button in buttons {send(0,button,point.0,point.1)}
        keys.removeAll()
        buttons.removeAll()
        wheel=[0,0]
    }
    private func modifiers(_ flags:NSEvent.ModifierFlags) {
        for (key,flag) in [(UInt32(29),NSEvent.ModifierFlags.control),(42,.shift),(56,.option)] {
            if flags.contains(flag) {
                if keys.insert(key).inserted {send(1,key,1,0)}
            } else if keys.remove(key) != nil {send(1,key,0,0)}
        }
    }
    override func flagsChanged(with event:NSEvent) {
        if enabled {modifiers(event.modifierFlags)}
    }
    override func keyDown(with e:NSEvent) {
        guard enabled else {return}
        if e.keyCode==53 {viewer?.endControl();return}
        guard !e.modifierFlags.contains(.command),let scan=scans[e.keyCode] else {return}
        modifiers(e.modifierFlags)
        keys.insert(scan)
        send(1,scan,1,e.isARepeat ? 1:0)
    }
    override func keyUp(with e:NSEvent) {
        if enabled,let scan=scans[e.keyCode],keys.remove(scan) != nil {send(1,scan,0,0)}
    }
    func remotePixel(at p:NSPoint)->(UInt32,UInt32)? {
        guard let image=viewer?.image,bounds.width>0,bounds.height>0,
              bounds.contains(p) || !buttons.isEmpty else {return nil}
        return (UInt32(max(0,min(image.width-1,Int((p.x-bounds.minX)*CGFloat(image.width)/bounds.width)))),
                UInt32(max(0,min(image.height-1,Int((p.y-bounds.minY)*CGFloat(image.height)/bounds.height)))))
    }
    private func locate(_ e:NSEvent)->Bool {
        guard enabled,let pixel=remotePixel(at:convert(e.locationInWindow,from:nil)) else {return false}
        point=pixel
        return true
    }
    private func pointer(_ e:NSEvent,_ mask:UInt32=0,_ down:Bool=false) {
        guard locate(e) else {return}
        if mask != 0 {
            if down {window?.makeFirstResponder(self);buttons.insert(mask)}
            else if buttons.remove(mask)==nil {return}
            modifiers(e.modifierFlags)
        }
        send(0,mask==0 ? 0x800:mask | (down ? 0x8000:0),point.0,point.1)
    }
    override func mouseDown(with e:NSEvent){pointer(e,0x1000,true)}
    override func mouseUp(with e:NSEvent){pointer(e,0x1000)}
    override func rightMouseDown(with e:NSEvent){pointer(e,0x2000,true)}
    override func rightMouseUp(with e:NSEvent){pointer(e,0x2000)}
    override func otherMouseDown(with e:NSEvent){if e.buttonNumber==2 {pointer(e,0x4000,true)}}
    override func otherMouseUp(with e:NSEvent){if e.buttonNumber==2 {pointer(e,0x4000)}}
    override func mouseMoved(with e:NSEvent){pointer(e)}
    override func mouseDragged(with e:NSEvent){pointer(e)}
    override func rightMouseDragged(with e:NSEvent){pointer(e)}
    override func otherMouseDragged(with e:NSEvent){pointer(e)}
    override func scrollWheel(with e:NSEvent) {
        guard locate(e) else {return}
        modifiers(e.modifierFlags)
        for (i,amount) in [e.scrollingDeltaY,-e.scrollingDeltaX].enumerated(){
            wheel[i]=max(-10,min(10,wheel[i]+Double(amount)/(e.hasPreciseScrollingDeltas ? 34:1)))
            while abs(wheel[i])>=1 {
                let positive=wheel[i]>0
                wheel[i]+=positive ? -1:1
                send(0,(i==0 ? 0x200:0x400) | (positive ? 120:0x188),point.0,point.1)
            }
        }
    }
}
