import AppKit

@MainActor
struct SessionWindow {
    let window:NSWindow
    let desktop:Workspace

    static let style:NSWindow.StyleMask=[.titled,.closable,.miniaturizable,.resizable]
    static let contentMinimum=NSSize(width:640,height:480)
    static let minimum=NSWindow.frameRect(forContentRect:NSRect(origin:.zero,size:contentMinimum),styleMask:style).size
    init(_ model:Model,near source:NSWindow,offset:Int,restored:NSRect?){
        desktop=Workspace(model:model,separate:true)
        let screen=source.screen ?? NSScreen.main
        let available=screen?.visibleFrame ?? source.frame
        let width=min(max(640,source.frame.width),available.width)
        let height=min(max(510,source.frame.height),available.height)
        let delta=CGFloat(24*(1+offset%7))
        let x=source.frame.minX+delta
        let y=source.frame.maxY-height-delta
        let frame=restored ?? NSRect(x:min(max(x,available.minX),available.maxX-width),
                         y:min(max(y,available.minY),available.maxY-height),width:width,height:height)
        let style=Self.style
        window=NSWindow(contentRect:NSWindow.contentRect(forFrameRect:frame,styleMask:style),
                        styleMask:style,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.tabbingMode = .disallowed
        window.acceptsMouseMovedEvents=true
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentViewController=desktop
        window.contentMinSize=Self.contentMinimum
        window.setFrame(frame,display:false)
    }
}

extension Application {
    func front(_ window:NSWindow){
        if window.isMiniaturized {window.deminiaturize(nil)}
        window.makeKeyAndOrderFront(nil)
        // An inactive PREVIEW app does not take the user's keyboard focus.
        #if PREVIEW
        setInputWindow(window)
        #else
        if window.isKeyWindow && inputWindow !== window {setInputWindow(window)}
        #endif
    }

    func setInputWindow(_ window:NSWindow){
        if window !== inputWindow {inputCanvas?.releaseInput()}
        inputWindow=window
        updateInput()
    }

    func availabilityChanged(_ canvas:Canvas){
        if inputCanvas === canvas || (canvas.window != nil && canvas.window === inputWindow) {
            updateInput()
        }
    }

    // Exactly one clipboard owner across all windows. A resign to another
    // application permits an in-flight copy to finish. Switching RDP desktops
    // immediately invalidates the old owner's outstanding clipboard requests.
    func updateInput(){
        let desktop=inputWindow?.contentViewController as? Workspace
        let next=desktop?.canvas.enabled==true ? desktop?.canvas:nil
        if inputCanvas !== next {
            if let old=inputCanvas {
                old.releaseInput()
                m.clipboard.reset(old)
            }
            inputCanvas=next
        }
        if let window=inputWindow,settingsWindow?.isVisible == true {
            settingsWindow?.follow(window,canvas:next)
        }
        routeClipboard(to:next)
        if let next {
            next.focus()
            m.clipboard.focus(next)
        }
    }

    func windowDidResignKey(_ notification:Notification){
        guard let window=notification.object as? NSWindow,inputWindow===window else{return}
        inputWindow=nil
        routeClipboard(to:nil)
        if let canvas=inputCanvas {
            canvas.releaseInput()
            m.clipboard.blur(canvas)
        }
    }
    func windowDidBecomeKey(_ notification:Notification){
        if let window=notification.object as? NSWindow {setInputWindow(window)}
    }
    func windowDidResize(_ notification:Notification){
        guard let window=notification.object as? NSWindow,let desktop=window.contentViewController as? Workspace else{return}
        desktop.resize()
        geometry.capture(window)
    }
    func windowDidChangeBackingProperties(_ notification:Notification){
        windowDidResize(notification)
    }
    func windowDidDeminiaturize(_ notification:Notification){
        guard let window=notification.object as? NSWindow else{return}
        restoreMainPlacement(window)
        guard let desktop=window.contentViewController as? Workspace else{return}
        desktop.canvas.resized()
        desktop.canvas.upload()
    }
    func windowShouldClose(_ sender:NSObject)->Bool {
        if sender === win && !windows.isEmpty {
            win.orderOut(nil)
            return false
        }
        return true
    }
    func windowWillClose(_ notification:Notification){
        guard !terminating,let window=notification.object as? NSWindow else{return}
        if window===settingsWindow {
            if (inputWindow===window || inputWindow==nil),let source=settingsWindow?.source,
               source.isVisible,!source.isMiniaturized {front(source)}
            return
        }
        if window===win {rememberManager();geometry.capture(window);return}
        guard let id=windows.first(where:{$0.value.window===window})?.key else{return}
        // Red close parks the desktop in the session list. Only the explicit
        // disconnect command or termination ends the transport.
        discardWindow(id,alreadyClosing:true)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if !win.isVisible || win.isMiniaturized {front(win)}
        return true
    }

    func detach(_ id:UInt64){
        if let existing=windows[id] {front(existing.window);return}
        let current=m.active==id
        let saved=geometry.saved(geometry.profiles[id],separate:true)
        let frame=saved?.restore(near:win,minimum:SessionWindow.minimum)?.frame
        let holder=SessionWindow(m,near:win,offset:windows.count,restored:frame)
        let desktop=holder.desktop
        let wasShowing=current && area.showing
        if current {
            desktop.pinned=area.pinned
            displayLibrary()
        }
        windows[id]=holder
        holder.window.delegate=self
        holder.window.title=m.session(id)?.name ?? L("connecting")
        desktop.activate(id)
        if wasShowing {desktop.openPanel()}
        front(holder.window)
        pulse(force:true)
    }

    func discardWindow(_ id:UInt64,alreadyClosing:Bool=false){
        guard let holder=windows.removeValue(forKey:id) else{return}
        geometry.capture(holder.window)
        geometry.transition(holder.window,active:false)
        holder.desktop.deactivate()
        holder.window.delegate=nil
        if inputWindow === holder.window {inputWindow=nil}
        // Also restore the manager when a peer disconnects or the user
        // presses Power while the manager was hidden.
        if windows.isEmpty && !win.isVisible && !terminating {front(win)}
        if !alreadyClosing {holder.window.close()}
        refreshItem()
    }

    func moveSession(_ id:UInt64){
        guard let session=m.session(id),session.state=="active" else{return}
        if let holder=windows[id] {
            let pinned=holder.desktop.pinned,showing=holder.desktop.showing
            discardWindow(id)
            area.pinned=pinned
            showSession(id)
            if showing {area.openPanel()}
        } else {
            detach(id)
        }
    }
    @objc func moveCurrentSession(){
        if let view=inputWindow?.contentViewController as? Workspace {moveSession(view.canvas.id)}
    }
    @objc func detachFromList(_ sender:NSMenuItem){moveSession(UInt64(sender.tag))}
}
