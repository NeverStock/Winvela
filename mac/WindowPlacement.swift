import AppKit
import CoreGraphics

// Store AppKit points relative to the top left of the display's work area.
// The global origin changes when displays move or the primary monitor changes.
struct WindowPlacement:Codable,Equatable {
    let display:String
    let left,top,width,height:CGFloat

    init(frame:NSRect,workArea:NSRect,display:String) {
        self.display=display
        left=frame.minX-workArea.minX
        top=workArea.maxY-frame.maxY
        width=frame.width
        height=frame.height
    }

    func frame(in bounds:NSRect,minimum:NSSize)->NSRect? {
        guard [left,top,width,height].allSatisfy({$0.isFinite}),
              width>0,height>0,bounds.width>0,bounds.height>0 else{return nil}
        let w=min(bounds.width,max(minimum.width,width))
        let h=min(bounds.height,max(minimum.height,height))
        let x=bounds.minX+min(max(0,left),bounds.width-w)
        let y=bounds.maxY-min(max(0,top),bounds.height-h)-h
        return NSRect(x:x,y:y,width:w,height:h)
    }

    @MainActor static func identity(_ screen:NSScreen)->String {
        guard let number=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid=CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else{
            return screen.localizedName
        }
        return CFUUIDCreateString(nil,uuid) as String
    }

    @MainActor init?(_ window:NSWindow){
        guard let screen=window.screen else{return nil}
        self.init(frame:window.frame,workArea:screen.visibleFrame,display:Self.identity(screen))
    }

    @MainActor func restore(near source:NSWindow,minimum:NSSize)->(frame:NSRect,scale:CGFloat)? {
        let screen=NSScreen.screens.first{Self.identity($0)==display} ?? source.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen,let rect=frame(in:screen.visibleFrame,minimum:minimum) else{return nil}
        return (rect,screen.backingScaleFactor)
    }
}

@MainActor
final class WindowMemory {
    // The connection editor may point to an entirely different PC by the
    // time a live window is moved. Bind the profile once at connect time.
    var profiles=[UInt64:String]()
    var manager:WindowPlacement?
    private var transitioning=Set<ObjectIdentifier>()
    #if PREVIEW
    static let suite="local.winvela.test."+UUID().uuidString
    private let defaults=UserDefaults(suiteName:WindowMemory.suite)!
    #else
    private let defaults=UserDefaults.standard
    #endif

    // Store separate frames for each profile in the main and detached windows.
    private func key(_ profile:String,_ separate:Bool)->String{
        "WinvelaWindow.v1."+(separate ? "separate.":"main.")+profile
    }

    func saved(_ profile:String?,separate:Bool)->WindowPlacement? {
        guard let profile,!profile.isEmpty,let data=defaults.data(forKey:key(profile,separate)) else{return nil}
        return try? JSONDecoder().decode(WindowPlacement.self,from:data)
    }

    func forget(_ profile:String){
        profiles=profiles.filter{$0.value != profile}
        for separate in [false,true] {defaults.removeObject(forKey:key(profile,separate))}
    }

    func transition(_ window:NSWindow,active:Bool){
        let id=ObjectIdentifier(window)
        if active {transitioning.insert(id)}else{transitioning.remove(id)}
    }

    func normal(_ window:NSWindow)->Bool{
        !window.styleMask.contains(.fullScreen) && !window.isMiniaturized &&
            !transitioning.contains(ObjectIdentifier(window))
    }

    func capture(_ window:NSWindow){
        guard normal(window),!window.inLiveResize,
              let desktop=window.contentViewController as? Workspace,
              let profile=profiles[desktop.canvas.id],
              let placement=WindowPlacement(window) else{return}
        if let previous=saved(profile,separate:desktop.separate) {
            if previous==placement {return}
            // Don't replace an external display's position with its temporary
            // constrained fallback just because the session was closed.
            if previous.restore(near:window,minimum:SessionWindow.minimum)?.frame==window.frame {return}
        }
        guard let data=try? JSONEncoder().encode(placement) else{return}
        defaults.set(data,forKey:key(profile,desktop.separate))
    }
}

extension Application {
    func rememberManager(){
        guard win.contentViewController===split,geometry.normal(win) else{return}
        geometry.manager=WindowPlacement(win)
        #if !PREVIEW
        win.saveFrame(usingName:"WinvelaNative")
        #endif
    }

    func windowDidMove(_ notification:Notification){
        if let window=notification.object as? NSWindow {geometry.capture(window)}
    }
    func windowDidEndLiveResize(_ notification:Notification){windowDidMove(notification)}
    func windowWillEnterFullScreen(_ notification:Notification){
        if let window=notification.object as? NSWindow {
            geometry.capture(window)
            if window===win {rememberManager()}
            geometry.transition(window,active:true)
        }
    }
    // A different desktop may have been selected while the main window
    // was full-screen or minimized. Its frame could not be applied then.
    func restoreMainPlacement(_ window:NSWindow){
        guard window===win,geometry.normal(window) else{return}
        let manager=window.contentViewController===split
        let position=manager ? geometry.manager:geometry.saved(geometry.profiles[area.canvas.id],separate:false)
        let minimum=manager ? window.contentMinSize:SessionWindow.minimum
        if let rect=position?.restore(near:window,minimum:minimum)?.frame,rect != window.frame {
            window.setFrame(rect,display:true)
        }
    }
    func windowDidExitFullScreen(_ notification:Notification){
        guard let window=notification.object as? NSWindow else{return}
        geometry.transition(window,active:false)
        restoreMainPlacement(window)
    }
    func windowDidFailToEnterFullScreen(_ window:NSWindow){geometry.transition(window,active:false)}
}
