#if PREVIEW
import SwiftUI
import ScreenCaptureKit
import AVFoundation
import AppKit
extension Application {
    func snapshot(_ name:String, window:NSWindow?=nil, toolbarOnly:Bool=false)async{
        let win=window ?? self.win!
        if #available(macOS 14.4,*),
           let content=try? await SCShareableContent.currentProcess,
           let own=content.windows.first(where:{$0.windowID==CGWindowID(win.windowNumber)}) {
            let filter=SCContentFilter(desktopIndependentWindow:own)
            let conf=SCStreamConfiguration()
            conf.width=Int(own.frame.width*win.backingScaleFactor)
            conf.height=Int(own.frame.height*win.backingScaleFactor)
            if toolbarOnly {
                let bar=area.controls.convert(area.controls.bounds,to:nil).insetBy(dx:-6,dy:-6)
                conf.sourceRect=CGRect(x:bar.minX,y:own.frame.height-bar.maxY,width:bar.width,height:bar.height)
                conf.width=Int(bar.width*win.backingScaleFactor)
                conf.height=Int(bar.height*win.backingScaleFactor)
            }
            conf.showsCursor=false
            conf.ignoreShadowsSingleWindow=true
            if let image=try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:conf) {
                let bmp=NSBitmapImageRep(cgImage:image)
                try? bmp.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:name+".png"))
                print("preview",name,own.frame)
                return
            }
        }
        win.displayIfNeeded()
        let v=win.contentView!.superview!
        v.layoutSubtreeIfNeeded()
        if let bmp=v.bitmapImageRepForCachingDisplay(in:v.bounds){
            v.cacheDisplay(in:v.bounds,to:bmp)
            try? bmp.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:name+".png"))
        }
        print("preview",name,win.windowNumber,v.bounds,win.contentLayoutRect)
        fflush(stdout)
    }
    func delay(_ s:Double=0.45)async{
        try? await Task.sleep(nanoseconds:UInt64(s*1e9))
    }
    func check(_ ok:Bool,_ description:String){
        if !ok {
            fputs("FAILED \(description)\n",stderr)
            exit(2)
        }
        print("OK",description)
        fflush(stdout)
    }
    func loopback(_ label:String,_ fit:Bool)async{
        m.pc=PC(name:label,host:"127.0.0.1",port:"33967",user:"unit",size:[1280,800],scale:150,fit:fit)
        m.pc.audio.live=fit
        m.save()
        m.password="sample"
        m.save(connect:true)
        for index in 0..<75 {
            if index%20==1{
                print("state",m.current?.state ?? "-",m.current?.frames ?? 0,area.canvas.id,area.canvas.window != nil,area.canvas.pipeline != nil,area.canvas.frame,m.notice)
                fflush(stdout)
            }
            if m.current?.state=="active" && area.canvas.texture != nil {break}
            await delay(0.1)
        }
        check(m.current?.state=="active" && area.canvas.texture != nil,"Metal frame "+label)
    }
    func checkVNC(alongside rdp:UInt64) async {
        guard let port=ProcessInfo.processInfo.environment["WINVELA_TEST_VNC_PORT"] else{return}
        m.pc=PC(name:"Studio",host:"127.0.0.1",user:"unit",remember:true)
        m.password="sample"
        m.selectProtocol(.vnc)
        check(m.pc.port=="5900" && m.password.isEmpty && m.pc.user.isEmpty && !m.pc.remember,
              "switching protocols clears credentials and resets the port")
        await delay()
        await snapshot("vnc-editor")
        m.pc.port=port
        m.pc.separate=true
        m.save()
        let saved=m.pc
        m.selectProtocol(.rdp)
        check(!saved.id.isEmpty && saved==m.pc && saved.kind == .vnc,"saved VNC profile keeps its protocol")
        m.password="sample"
        m.save(connect:true)
        for _ in 0..<70 where windows.values.first?.desktop.canvas.texture==nil {await delay(0.1)}
        guard let holder=windows.values.first else{check(false,"VNC window");return}
        let desktop=holder.desktop, id=desktop.canvas.id
        check(m.session(id)?.kind == .vnc && m.session(id)?.state=="active" && m.session(rdp)?.state=="active",
              "VNC and RDP sessions coexist")
        check(desktop.canvas.remoteSize==CGSize(width:960,height:600) && desktop.microphone.isHidden &&
              desktop.speaker.isHidden && m.clipboard.status==0,"VNC Metal texture and session controls")
        desktop.openPanel()
        await delay()
        await snapshot("vnc-desktop",window:holder.window)
        // The fixture ends its connection when it receives the key release.
        vc_text(m.core,id,"x")
        for _ in 0..<40 where m.session(id) != nil {await delay(0.1)}
        check(windows[id]==nil && m.sessions.count==1 && m.session(rdp)?.state=="active",
              "server-initiated VNC disconnect leaves RDP running")
        m.absorb(m.call(["op":"delete","profile":saved.id]))
        m.pc=PC()
    }
    func pressFind(_ window:NSWindow){
        let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
            context:nil,characters:"f",charactersIgnoringModifiers:"f",isARepeat:false,keyCode:3)!
        check(NSApp.mainMenu?.performKeyEquivalent(with:key)==true,"Cmd+F handled by the menu")
    }
    func checkRemoteFind(_ desktop:Workspace){
        let canvas=desktop.canvas, id=canvas.id, window=desktop.view.window!
        pressFind(window)
        pulse(force:true)
        check(m.session(id)?.state=="active","Cmd+F keeps the RDP connection alive")
        check(inputWindow===window && inputCanvas===canvas && canvas.id==id && canvas.keys.isEmpty &&
              window.contentViewController===desktop,"Cmd+F keeps focus on the same desktop, separate=\(desktop.separate)")
    }
    @discardableResult
    func openPreferences(_ origin:NSWindow)->SettingsWindow {
        let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:origin.windowNumber,
            context:nil,characters:",",charactersIgnoringModifiers:",",isARepeat:false,keyCode:43)!
        check(NSApp.mainMenu?.performKeyEquivalent(with:key)==true,"Cmd+, opens Settings")
        let dialog=settingsWindow!
        check(dialog.isVisible && inputWindow===dialog && inputCanvas==nil && dialog.title==L("settings"),
              "settings takes local input focus")
        return dialog
    }
    func pickLanguage(_ id:String,in dialog:SettingsWindow) {
        let item=dialog.language.itemArray.first{($0.representedObject as? String)==id}!
        dialog.language.select(item)
        _=dialog.language.sendAction(dialog.language.action,to:dialog.language.target)
    }
    func switchSharing(_ dialog:SettingsWindow){
        let control=dialog.sharing
        control.state = control.state == .on ? .off:.on
        _=control.sendAction(control.action,to:control.target)
    }
    func testClipboard() async {
        let canvas=area.canvas, clip=canvas.clipboard, board=clip.board
        clip.focus(canvas)
        for _ in 0..<40 where clip.status==0 {await delay(0.05)}
        check(clip.status==1,"CLIPRDR connected, no initial disclosure")
        board.clearContents()
        board.setString("Мак\n\t🌍",forType:.string)
        let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,characters:"v",charactersIgnoringModifiers:"v",isARepeat:false,keyCode:9)!
        win.makeFirstResponder(canvas)
        check(NSApp.mainMenu?.performKeyEquivalent(with:key)==true,"Cmd+V routes through Edit menu")
        for _ in 0..<60 where board.string(forType:.string) != "ОК\n🌍" {await delay(0.05)}
        check(board.string(forType:.string)=="ОК\n🌍","CLIPRDR Ctrl+V, UTF-16, CRLF, tab and emoji")
        await delay(0.25)
        check(clip.status==1,"no echo after remote write")
        let prefs=openPreferences(win)
        await delay(0.25)
        check(clip.status==0 && prefs.channel.stringValue.contains(L("clipAvailable")),
              "settings reads channel status without activating it")
        await snapshot("settings-connected",window:prefs)
        let frame=prefs.frame
        switchSharing(prefs)
        check(!clip.enabled && prefs.channel.stringValue.contains(L("clipOff")) && prefs.frame==frame,
              "switch disables sharing without moving controls")
        prefs.performClose(nil)
        check(inputCanvas===canvas && !prefs.isVisible,"closing settings returns to live session")
        let count=board.changeCount
        canvas.copy(nil)
        await delay(0.35)
        check(board.changeCount==count && clip.status==0,"disabled clipboard ignores remote copy")
        let again=openPreferences(win)
        check(again===prefs && again.sharing.state == .off,"reopen shows stored clipboard choice")
        switchSharing(again)
        again.performClose(nil)
        check(inputCanvas===canvas && clip.enabled && clip.status==1,"re-enable clipboard on return")
        let copyKey=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,characters:"c",charactersIgnoringModifiers:"c",isARepeat:false,keyCode:8)!
        check(NSApp.mainMenu?.performKeyEquivalent(with:copyKey)==true,"Cmd+C routes through Edit menu")
        clip.blur(canvas)
        for _ in 0..<40 where board.changeCount==count {await delay(0.05)}
        check(board.changeCount != count && board.string(forType:.string)=="ОК\n🌍","Windows copy to macOS during focus change")
        clip.focus(canvas)
        var data=Data(repeating:0,count:48)
        data[0]=40;data[4]=1;data[8]=2;data[12]=1;data[14]=24;data[40]=255;data[46]=255
        let image=ClipboardCodec.image(data)!
        check(image.bitmapData![0]==255 && image.bitmapData![6]==255 && ClipboardCodec.image(data.dropLast())==nil,"DIB row order, padding and bounds")
        board.clearContents()
        board.setData(image.tiffRepresentation!,forType:.tiff)
        let old=board.changeCount
        canvas.paste(nil)
        for _ in 0..<60 where board.changeCount==old {await delay(0.05)}
        let returned=board.data(forType:.tiff).flatMap{NSBitmapImageRep(data:$0)}
        check(board.changeCount != old && returned?.pixelsWide==1 && returned?.pixelsHigh==2,"DIB round trip")
        board.clearContents()
        board.setString("private",forType:.string)
        board.setData(Data(),forType:.init("org.nspasteboard.ConcealedType"))
        clip.sync(canvas,force:true)
        await delay(0.2)
        check(clip.status==1,"concealed clipboard excluded")
        clip.blur(canvas)
        board.clearContents()
        board.setString("Мак\n\t🌍",forType:.string)
        clip.sync(canvas,force:true)
        check(clip.status==0,"no background publication")
        clip.focus(canvas)
        for _ in 0..<40 where clip.status != 3 {await delay(0.05)}
        check(clip.status==3,"new local copy announced automatically")
    }
    func testHugeClipboard(_ tmp:URL) async {
        let canvas=area.canvas,clip=canvas.clipboard,board=clip.board
        let size:UInt64=(1<<32)+37
        let large=tmp.appendingPathComponent("large.bin")
        do {
            try Data().write(to:large)
            let f=try FileHandle(forWritingTo:large)
            try f.seek(toOffset:size-4)
            try f.write(contentsOf:Data("TAIL".utf8))
            try f.close()
            board.clearContents()
            check(board.writeObjects([large as NSURL]),"sparse 4 GiB + 37 byte file selected")
            let initial=board.changeCount
            canvas.paste(nil)
            for _ in 0..<160 where board.changeCount==initial { await delay(0.05) }
            check(board.string(forType:.string)=="ОК\n🌍","64-bit file upload size and high offset over RDP")
            if ProcessInfo.processInfo.environment["WINVELA_LARGE_TEST"] != "1" {return}
            let old=board.changeCount
            canvas.copy(nil)
            clip.blur(canvas)
            for _ in 0..<9000 {
                if board.changeCount != old {break}
                await delay(0.05)
            }
            guard let list=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],
                  let file=list.first,file.lastPathComponent=="received.bin" else{
                check(false,"4 GiB download reached Finder");return
            }
            let r=try FileHandle(forReadingFrom:file)
            let end=try r.seekToEnd()
            try r.seek(toOffset:size-4)
            let tail=try r.read(upToCount:4)
            try r.close()
            check(end==size && tail==Data("TAIL".utf8),"full 4 GiB + 37 byte download and high-offset tail contents after delayed list")
            clip.focus(canvas)
            board.clearContents()
            try FileManager.default.removeItem(at:file)
        } catch {check(false,"large file preparation or verification")}
    }
    func testContextFile() async {
        let canvas=area.canvas, clip=canvas.clipboard, board=clip.board
        func click(_ right:Bool) {
            let point=canvas.convert(CGPoint(x:right ? 200:280,y:right ? 260:335),to:nil)
            for down in [true,false] {
                let type:NSEvent.EventType=right ? (down ? .rightMouseDown:.rightMouseUp):(down ? .leftMouseDown:.leftMouseUp)
                let event=NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],
                    timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,
                    context:nil,eventNumber:1,clickCount:1,pressure:down ? 1:0)!
                switch type {
                case .rightMouseDown:canvas.rightMouseDown(with:event)
                case .rightMouseUp:canvas.rightMouseUp(with:event)
                case .leftMouseDown:canvas.mouseDown(with:event)
                default:canvas.mouseUp(with:event)
                }
            }
        }
        let old=board.changeCount
        click(true)
        let escape=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,
            context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!
        canvas.keyDown(with:escape)
        canvas.keyUp(with:escape)
        click(false) // The test peer offers a file even after Escape.
        await delay(0.35)
        check(board.changeCount==old && !clip.files.busy,"Escape cancels a context menu without copying")
        click(true)
        // An unrelated offer between opening a menu and choosing Copy must be ignored.
        canvas.chord([29,46])
        await delay(0.35)
        check(board.changeCount==old && !clip.files.busy,"right-click alone does not request files")
        click(false)
        clip.blur(canvas)
        for _ in 0..<80 where board.changeCount==old {await delay(0.05)}
        guard let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],
              urls.count==1,let url=urls.first else{check(false,"context menu produced a Finder file");return}
        let expected=Data(([UInt8(255),254])+("session bpp:i:32\r\n".utf8.flatMap{[$0,UInt8(0)]}))
        check(url.lastPathComponent=="Рабочий ПК.rdp" && (try? Data(contentsOf:url))==expected,
              "Windows context menu to Finder preserves .rdp extension, Unicode name and exact bytes")
        check(board.types?.contains(.fileURL)==true && getxattr(url.path,"com.apple.quarantine",nil,0,0,0)>0,
              "context copy publishes a quarantined file URL")
        clip.focus(canvas)
        await delay(0.15)
    }

    func testFileClipboard() async {
        let canvas=area.canvas, clip=canvas.clipboard, board=clip.board
        let fm=FileManager.default
        let tmp=URL(fileURLWithPath:directory).appendingPathComponent("Selection")
        let a=tmp.appendingPathComponent("alpha.bin"),b=tmp.appendingPathComponent("Folder")
        let data=Data((0..<650123).map{UInt8($0%251)})
        do {
            try fm.createDirectory(at:b.appendingPathComponent("Empty"),withIntermediateDirectories:true)
            try data.write(to:a)
            try Data().write(to:b.appendingPathComponent("ф.txt"))
        } catch {check(false,"test selection");return}
        board.clearContents()
        check(board.writeObjects([a as NSURL,b as NSURL]),"Finder multi-item selection")
        let change=board.changeCount
        clip.sync(canvas,force:true)
        await delay(0.25)
        check(clip.status==1 && !clip.files.busy,"Finder selection requires explicit paste")
        canvas.paste(nil)
        for _ in 0..<180 where !clip.files.speedVisible {await delay(0.015)}
        check(clip.files.speedVisible,"upload speed and ETA appear while serving file ranges")
        await snapshot("files-sending")
        for _ in 0..<150 where board.changeCount==change {await delay(0.05)}
        check(board.string(forType:.string)=="ОК\n🌍","server verified Mac file ranges, folder, empty folder and zero-length file")
        let old=board.changeCount
        canvas.chord([29,46]) // remote app publishes files without a local Copy
        await delay(0.55)
        check(board.changeCount==old && !clip.files.busy,"no unsolicited Windows file download")
        canvas.copy(nil)
        for _ in 0..<40 where !clip.files.receiving {await delay(0.025)}
        check(clip.files.receiving,"Windows file download progress")
        await snapshot("files-progress")
        clip.files.cancelFromProgress()
        await delay(0.5)
        check(!clip.files.busy && board.changeCount==old,"cancelled file download leaves the Mac clipboard untouched")
        canvas.copy(nil)
        for _ in 0..<40 where !clip.files.receiving {await delay(0.025)}
        check(clip.files.receiving,"file retry after cancel")
        clip.reset(canvas)
        clip.focus(canvas)
        await delay(0.5)
        check(!clip.files.busy && board.changeCount==old,"switching clipboard owner rejects stale file replies")
        canvas.copy(nil)
        clip.blur(canvas)
        for _ in 0..<180 where !clip.files.speedVisible {await delay(0.015)}
        check(clip.files.speedVisible,"download speed and ETA while Finder has focus")
        await snapshot("files-receiving")
        for _ in 0..<150 where board.changeCount==old {await delay(0.05)}
        guard let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],urls.count==2 else {
            check(false,"Windows files reach Finder after Cmd-Tab");return
        }
        check(urls.map(\.lastPathComponent)==["Вход","ноль.txt"],"Windows files reach Finder after Cmd-Tab")
        let file=urls[0].appendingPathComponent("Папка/данные.bin")
        check((try? Data(contentsOf:file))==data,"Windows file size query, short blocks and exact byte comparison")
        var dir:ObjCBool=false
        check(fm.fileExists(atPath:urls[0].appendingPathComponent("Пусто").path,isDirectory:&dir) && dir.boolValue && (try? Data(contentsOf:urls[1]))==Data(),"empty folder and empty file reach Finder")
        check(getxattr(file.path,"com.apple.quarantine",nil,0,0,0)>0,"Windows files carry quarantine metadata")
        clip.focus(canvas)
        await delay(0.18)
        await snapshot("files-ready")
        canvas.copy(nil)
        for _ in 0..<40 where !clip.files.receiving {await delay(0.025)}
        board.clearContents()
        board.setString("newer",forType:.string)
        clip.sync(canvas,force:true)
        await delay(0.55)
        check(!clip.files.busy && board.string(forType:.string)=="newer","new Mac copy wins over pending Windows files")
        await testContextFile()
        let timing=FileProgress(done:100,total:376152,speed:100)
        check(ClipboardFiles.remaining(timing)=="1:02:41" && ClipboardFiles.remaining(FileProgress())=="—","ETA rounding, hours and zero rate")
        await testHugeClipboard(tmp)
        clip.files.clear()
        board.clearContents()
        board.setString("Мак\n\t🌍",forType:.string)
        clip.sync(canvas,force:true)
        try? fm.removeItem(at:tmp)
    }
    func testWindows(_ a:UInt64,_ b:UInt64) async {
        let sessions=m.sessions.map(\.id)
        area.openPanel()
        area.textMode.menu?.performActionForItem(at:2)
        check(area.canvas.raw && area.textMode.selectedMode.state == .on,"choose PC keyboard layout")
        area.textMode.menu?.performActionForItem(at:2)
        check(area.canvas.raw,"reselecting the current mode does not toggle it")
        area.moveButton.performClick(nil)
        await delay(0.4)
        check(windows.count==1 && m.active==nil && win.contentViewController===split,"detach current session to native window")
        let first=windows[a]!
        check(first.desktop.canvas.id==a && first.desktop.canvas.texture != nil && first.desktop.canvas.raw,"same session, Metal frame and input mode")
        check(first.desktop.moveButton.image != nil && first.window.title==m.session(a)?.name,"return button and session title")
        showSession(b)
        await delay(0.3)
        check(m.active==b && windows[a]?.window===first.window && inputCanvas===area.canvas,"main and detached session visible")
        area.canvas.send(1,30,1)
        area.canvas.keys.insert(30)
        showSession(a)
        check(area.canvas.keys.isEmpty && inputCanvas===first.desktop.canvas && windows.count==1,"focus existing window and release held keys")
        checkRemoteFind(first.desktop)
        check(m.active==b,"Cmd+F in a separate window leaves the main desktop in place")
        let edit=NSApp.mainMenu?.items.first{$0.submenu?.title==L("edit")}?.submenu
        let paste=edit?.items.first{$0.action == #selector(Canvas.paste(_:))}
        check(paste?.target as? Canvas === first.desktop.canvas,"clipboard menu follows focus")
        front(win)
        check(inputCanvas===area.canvas && paste?.target as? Canvas === area.canvas,"clipboard returns to main canvas")
        // A context-menu copy on the first desktop stays private until the user pastes on the second.
        let clip=area.canvas.clipboard, board=clip.board
        check(board.types?.contains(.fileURL)==true && clip.status==1 && !clip.files.offering,
              "switching desktops does not offer files")
        let shortcut=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,
            characters:"v",charactersIgnoringModifiers:"v",isARepeat:false,keyCode:9)!
        let prior=board.changeCount
        check(NSApp.mainMenu?.performKeyEquivalent(with:shortcut)==true,"Cmd+V routes through Edit menu")
        for _ in 0..<100 where board.changeCount==prior {await delay(0.05)}
        check(board.string(forType:.string)=="ОК\n🌍","second desktop verified the original Unicode filename and bytes")
        let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command,.shift],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,characters:"O",charactersIgnoringModifiers:"O",isARepeat:false,keyCode:31)!
        check(NSApp.mainMenu?.performKeyEquivalent(with:key)==true,"Cmd+Shift+O goes through Window menu")
        await delay(0.5)
        check(windows.count==2 && m.active==nil && m.sessions.map(\.id)==sessions,"two detached desktops without reconnect")
        let second=windows[b]!
        check(first.desktop.speaker.isEnabled && !second.desktop.speaker.isEnabled &&
              m.session(a)?.audio==13 && m.session(b)?.audio==0,"moving desktops preserves individual audio choices")
        first.desktop.toggleSpeaker()
        check(m.session(a)?.audio==12 && m.session(b)?.audio==0,"mute one desktop without changing the other")
        let focusBefore=inputCanvas
        let dialog=openPreferences(second.window)
        check(dialog.source===second.window && dialog.channel.stringValue.contains(second.window.title),
              "settings follows the selected separate desktop")
        pickLanguage("en",in:dialog)
        check(dialog.title=="Settings" && inputCanvas==nil && m.sessions.map(\.id)==sessions,
              "change language in settings while two desktops are open")
        dialog.cancelOperation(nil)
        check(!dialog.isVisible && inputCanvas===focusBefore && focusBefore===second.desktop.canvas,
              "Escape returns to the originating separate desktop")
        for (id,_) in Language.supported {
            applyLanguage(id)
            let edit=NSApp.mainMenu?.items.first{$0.submenu?.title==L("edit")}?.submenu
            let target=edit?.items.first{$0.action == #selector(Canvas.paste(_:))}?.target as? Canvas
            check(inputCanvas===focusBefore && target===focusBefore && m.sessions.map(\.id)==sessions &&
                  first.desktop.textMode.selectedMode.title==L("keyMode") && second.desktop.textMode.selectedMode.title==L("textMode") &&
                  first.desktop.moveButton.toolTip==L("moveIn") && !first.desktop.info.stringValue.contains("\u{00b7}"),
                  "two live desktops in "+id)
        }
        applyLanguage("ru")
        check(second.desktop.canvas.enabled && second.desktop.canvas.remoteSize.width==1280 && !second.desktop.canvas.raw,"fixed desktop keeps independent input mode")
        let size=first.desktop.canvas.remoteSize
        first.window.setContentSize(NSSize(width:776,height:520))
        second.window.setContentSize(NSSize(width:842,height:560))
        let visible=win.screen!.visibleFrame
        first.window.setFrameOrigin(NSPoint(x:visible.minX+35,y:visible.minY+40))
        second.window.setFrameOrigin(NSPoint(x:visible.minX+140,y:visible.minY+75))
        await delay(1.0)
        let profileA=geometry.profiles[a]!,profileB=geometry.profiles[b]!
        let frameA=first.window.frame,frameB=second.window.frame
        check(profileA != profileB && geometry.saved(profileA,separate:true)==WindowPlacement(first.window)
              && geometry.saved(profileB,separate:true)==WindowPlacement(second.window),"window positions belong to their own profiles")
        let actual=first.desktop.canvas.remoteSize
        if ProcessInfo.processInfo.environment["WINVELA_NO_DISP"]==nil {
            let expected=dimensions(first.desktop.canvas.bounds.size,first.window.backingScaleFactor)
            check(actual != size && [Int(actual.width),Int(actual.height)]==expected,"background window adapts to its own dimensions")
        }
        check(second.desktop.canvas.remoteSize==CGSize(width:1280,height:800),"fixed resolution unaffected by resizing either window")
        second.desktop.openPanel()
        first.desktop.hidePanel()
        check(!first.desktop.showing && second.desktop.showing,"panels are independent")
        first.desktop.openPanel()
        first.desktop.moveButton.performClick(nil)
        await delay()
        check(m.active==a && windows[a]==nil && windows[b]?.window===second.window && area.canvas.raw,"return desktop to main window")
        check(m.sessions.map(\.id)==sessions && area.canvas.texture != nil,"return keeps RDP connection alive")
        second.window.performClose(nil)
        await delay()
        check(windows.isEmpty && m.active==a && m.session(b)?.state=="active","red close keeps session in switcher")
        detach(b)
        await delay(0.35)
        check(windows[b]?.window.frame==frameB && frameA != frameB,"previous separate frame restored on manual detach")
        windows[b]?.desktop.stop()
        await delay(0.35)
        check(windows.isEmpty && m.sessions.map(\.id)==[a] && m.active==a,"power button disconnects only its own session")
        library()
        m.pc=PC(name:"Отдельное окно",host:"127.0.0.1",port:"33967",user:"unit",size:[1280,800],scale:150,fit:false)
        m.password="sample"
        m.save(connect:true,separate:true)
        for _ in 0..<80 where windows.values.first?.desktop.canvas.texture==nil {await delay(0.1)}
        check(windows.count==1 && windows.values.first?.desktop.canvas.texture != nil && m.active==nil,"connect directly in a new window")
        let third=windows.values.first!
        let c=third.desktop.canvas.id
        win.performClose(nil)
        check(!win.isVisible && third.window.isVisible && m.session(c)?.state=="active","closing manager keeps independent windows live")
        third.window.performClose(nil)
        await delay()
        check(win.isVisible && windows.isEmpty && m.session(c)?.state=="active","last separate window restores manager")
        detach(c)
        await delay(0.3)
        win.performClose(nil)
        windows[c]?.desktop.stop()
        await delay()
        check(windows.isEmpty && win.isVisible && m.sessions.map(\.id)==[a],"disconnecting last window restores hidden manager")
    }
    func testProfileWindows() async {
        let screen=win.screen!.visibleFrame
        let absent=WindowPlacement(frame:NSRect(x:-3800,y:-320,width:3840,height:2100),
                                   workArea:NSRect(x:-4096,y:0,width:4096,height:2160),display:"missing-monitor")
        let bounds=NSRect(x:10,y:40,width:1180,height:730)
        check(absent.frame(in:bounds,minimum:SessionWindow.minimum)==bounds,"large external window fits smaller work area")
        check(screen.contains(absent.restore(near:win,minimum:SessionWindow.minimum)!.frame),"missing monitor falls back to visible screen")
        let manager=win.frame
        let profile=m.computers.first{$0.host=="127.0.0.1" && $0.fit}!
        let other=m.computers.first{$0.host=="127.0.0.1" && !$0.fit}!
        let stored=WindowMemory()
        let separate=stored.saved(profile.id,separate:true)!
        let expected=separate.restore(near:win,minimum:SessionWindow.minimum)!.frame
        let otherFrame=stored.saved(other.id,separate:true)
        m.pc=profile
        m.pc.separate=true
        m.pc.name="Окно по умолчанию"
        m.save()
        let reload=Model(directory:directory)
        m.pc=reload.computers.first{$0.id==profile.id}!
        check(m.pc.separate && !reload.computers.first{$0.id==other.id}!.separate,"automatic opening preference survives reload per PC")
        m.password="sample"
        m.save(connect:true)
        for _ in 0..<80 where windows.values.first?.desktop.canvas.texture==nil {await delay(0.1)}
        check(m.active==nil && windows.count==1 && windows.values.first?.window.frame==expected,"automatic separate window restores saved frame after reconnect")
        let w=windows.values.first!
        let initial=initialSize(profile:profile.id,separate:true)
        check(initial==dimensions(w.desktop.canvas.bounds.size,w.window.backingScaleFactor),"initial RDP dimensions match restored window")
        geometry.transition(w.window,active:true)
        w.window.setFrame(NSRect(x:screen.minX,y:screen.minY,width:914,height:624),display:true)
        geometry.capture(w.window)
        check(geometry.saved(profile.id,separate:true)==separate,"full-screen transition cannot overwrite normal placement")
        w.window.setFrame(expected,display:true)
        geometry.transition(w.window,active:false)
        stop(w.desktop.canvas.id)
        m.password="sample"
        m.save(connect:true,separate:false)
        for _ in 0..<80 where area.canvas.texture==nil {await delay(0.1)}
        check(m.active != nil && windows.isEmpty && m.pc.separate,"one-time main window override preserves default")
        win.setFrame(NSRect(x:screen.minX+45,y:screen.minY+80,width:868,height:590),display:true)
        await delay(0.25)
        let main=win.frame
        let id=m.active!
        library()
        check(win.frame==manager,"manager keeps its own frame")
        showSession(id)
        check(win.frame==main && geometry.saved(profile.id,separate:true)==separate,"main and separate placements are independent")
        stop(id)
        geometry.forget(profile.id)
        check(stored.saved(profile.id,separate:true)==nil && stored.saved(profile.id,separate:false)==nil &&
              stored.saved(other.id,separate:true)==otherFrame,"cleanup removes only one PC's placements")
    }
    // Hold the pre-connection state without racing the loopback server.
    func checkWaitingLayout() async {
        let id:UInt64=99
        let language=Language.shared.selection
        showSession(id)
        for separate in [false,true] {
            if separate {detach(id)}
            let desktop=windows[id]?.desktop ?? area!
            let window=desktop.view.window!
            window.title="Office"
            if separate {window.setContentSize(NSSize(width:651,height:505))}
            await delay(0.15)
            for (code,_) in Language.supported {
                Language.shared.choose(code,persist:false)
                desktop.localize()
                for (state,key) in [("connecting","connecting"),("verify","verifying")] {
                    desktop.status(Connection(id:id,name:window.title,address:"office.example",state:state,
                        udp:0,rtt:0,scale:100,audio:0,frames:0,fit:true,fp:nil,cn:nil,message:nil,
                        changed:nil,current:nil,previous:nil))
                    desktop.view.layoutSubtreeIfNeeded()
                    let bounds=desktop.view.bounds
                    let items=desktop.waiting.arrangedSubviews
                    let frames=items.map{desktop.view.convert($0.bounds,from:$0)}
                    let group=frames.reduce(NSRect.null){$0.union($1)}
                    let centered=frames.allSatisfy{!$0.isEmpty && abs($0.midX-bounds.midX)<=0.5} &&
                        abs(group.midY-bounds.midY)<=0.5
                    if !centered {print("Waiting layout",bounds,frames)}
                    check(desktop.separate==separate && !desktop.waiting.isHidden && frames.count==3 && centered &&
                          desktop.waitLabel.stringValue==L(key) &&
                          desktop.waitLabel.frame.width+1 >= desktop.waitLabel.intrinsicContentSize.width,
                          "centered \(key) \(code) separate=\(separate)")
                    if code=="ru" && key=="connecting" {
                        await delay(0.1)
                        await snapshot(separate ? "connecting-separate":"connecting",window:window)
                    }
                }
            }
        }
        discardWindow(id)
        applyLanguage(language)
        front(win)
    }
    func checkCertificatePrompts() {
        let fp=Array(repeating:"AB",count:32).joined(separator:":")
        let old=Array(repeating:"12",count:32).joined(separator:":")
        func sample(_ changed:Bool,_ current:Bool)->Connection {
            Connection(id:99,name:"Office",address:"office.example:3390",state:"verify",
                       udp:0,rtt:0,scale:100,audio:0,frames:0,fit:true,fp:fp,cn:"OFFICE",
                       message:nil,changed:changed,current:current,previous:changed ? old:nil)
        }
        for (changed,current) in [(false,true),(true,true),(false,false)] {
            let session=sample(changed,current)
            let alert=certificateAlert(session)
            let expected=[L("cancel"),L("trustOnce")]+(current ? [L(changed ? "replaceCert":"rememberCert")]:[])
            check(alert.buttons.map{$0.title}==expected && alert.informativeText.contains(session.address),
                  "certificate decisions for changed=\(changed), current=\(current)")
            let field=alert.accessoryView as! NSTextField
            let text=field.stringValue
            check(text.contains(L("previousCert"))==changed && text.contains("12:12")==changed &&
                  text.contains("AB:AB") && alert.informativeText.contains(L("certDate")) != current,
                  "certificate fingerprint and validity details")
            alert.layout()
            let size=field.cell!.cellSize(forBounds:NSRect(x:0,y:0,width:field.frame.width,height:1000))
            check(size.height<=field.frame.height,"certificate fingerprints fit without clipping")
        }
    }
    func checkLanguages() async {
        check(Language.resolve(["zh-TW"])=="zh-Hant" && Language.resolve(["zh-Hans-HK"])=="zh-Hans" &&
              Language.resolve(["ar","uk-UA"])=="uk" && Language.resolve(["pt-BR"])=="pt" &&
              Language.resolve(["sv-SE"])=="en","locale matching, scripts and fallback")
        let saved=m.pc
        let prefs=openPreferences(win)
        let options=prefs.language.itemArray.compactMap{$0.representedObject as? String}
        check(options==["auto"]+Language.supported.map{$0.0},"all 16 languages and system default in Settings")
        let app=NSApp.mainMenu!.items.first!.submenu!
        let edit=NSApp.mainMenu!.items.first{$0.submenu?.title==L("edit")}!.submenu!
        check(updates.automatic && prefs.updateSwitch.state == .on,"daily updates enabled by default")
        prefs.updateSwitch.state = .off
        _=prefs.updateSwitch.sendAction(prefs.updateSwitch.action,to:prefs.updateSwitch.target)
        check(!Updates(app:self).automatic && updates.canCheck,"update opt-out persists and manual checks remain available")
        prefs.updateSwitch.state = .on
        _=prefs.updateSwitch.sendAction(prefs.updateSwitch.action,to:prefs.updateSwitch.target)
        check(updates.automatic,"restore update preference")
        check(!app.items.contains{$0.submenu?.title==L("language")} &&
              !edit.items.contains{$0.title==L("clipboard")} && edit.items.contains{$0.title==L("typePaste")},
              "old preference items removed, paste action preserved")
        check(openPreferences(prefs)===prefs && prefs.source===win,"repeated shortcut reuses settings")
        prefs.appearance=NSAppearance(named:.aqua)
        await delay(0.25)
        await snapshot("settings-ru",window:prefs)
        pickLanguage("auto",in:prefs)
        check(Language.shared.selection=="auto" && prefs.language.titleOfSelectedItem==L("automatic"),
              "system default selection")
        pickLanguage("en",in:prefs)
        await delay(0.2)
        check(win.title=="Connections" && m.pc==saved && L("fit")=="Fit to window","settings updates live without changing profile")
        m.tell("error.auth\nTEST_ERROR (0x1234)",true,source:"test.example")
        for (id,_) in Language.supported {
            pickLanguage(id,in:prefs)
            let release=WinvelaRelease(version:"1.0.0",size:1,digest:"",
                                       notes:WinvelaRelease.changes(in:"- **Ctrl+F** in Windows"))
            let offer=updates.offerAlert(release)
            let notes=offer.accessoryView as? UpdateNotesView
            check(NSApp.mainMenu?.items.first?.submenu?.items.contains{$0.title==L("updateCheck")}==true &&
                  prefs.updateSwitch.accessibilityLabel()==L("updateAuto") &&
                  offer.messageText.contains(release.version) &&
                  notes?.title.stringValue==L("updateNotes") && notes?.text.string.contains("Ctrl+F in Windows")==true &&
                  offer.buttons.map{$0.title}==[L("updateInstall"),L("updateLater")],
                  "update menu, switch and offer in "+id)
            check(prefs.title==L("settings") && prefs.language.selectedItem?.representedObject as? String == id &&
                  NSApp.mainMenu?.items.first?.submenu?.items.contains{$0.title==L("settings")+"…"}==true &&
                  win.title==L("connections") && win.title != "connections" &&
                  m.notice.contains("TEST_ERROR") && !m.notice.contains("error.auth") &&
                  L("deletePCQuestion","%@name").contains("%@name") &&
                  NSApp.mainMenu!.items.contains{$0.submenu?.title==L("edit")} &&
                  bar.items.first{$0.itemIdentifier == .create}?.label==L("newPC"),"localized manager "+id)
        }
        m.tell("")
        let empty=WinvelaRelease(version:"1.0.0",size:1,digest:"",notes:[])
        check(updates.offerAlert(empty).accessoryView==nil,"no empty release notes panel")
        let long=WinvelaRelease(version:"1.0.0",size:1,digest:"",
                 notes:WinvelaRelease.changes(in:String(repeating:"- Read [details](https://example.com) in Winvela\n",count:60)))
        let longOffer=updates.offerAlert(long)
        longOffer.layout()
        longOffer.window.orderFront(nil)
        await delay(0.3)
        let list=longOffer.accessoryView as! UpdateNotesView
        check(list.text.frame.height > list.scroll.contentSize.height && list.scroll.hasVerticalScroller &&
              list.scroll.contentView.bounds.minY==0 && !list.text.isEditable &&
              list.text.isSelectable && !list.text.string.contains("https://") &&
              list.text.textStorage?.attribute(.link,at:7,effectiveRange:nil)==nil,
              "long notes open at the top without active links")
        list.text.scrollToEndOfDocument(nil)
        await delay(0.3)
        check(list.scroll.contentView.bounds.minY>0,"scroll to the end of release notes")
        longOffer.window.orderOut(nil)
        pickLanguage("de",in:prefs)
        prefs.appearance=NSAppearance(named:.darkAqua)
        await delay(0.25)
        await snapshot("settings-dark-de",window:prefs)
        prefs.performClose(nil)
        check(inputWindow===win && !prefs.isVisible,"settings closed back to library")
        prefs.appearance=NSAppearance(named:.aqua)
        await delay(0.2)
        func searchField(_ view:NSView)->NSSearchField? {
            if let field=view as? NSSearchField {return field}
            for child in view.subviews {if let match=searchField(child) {return match}}
            return nil
        }
        check(searchField(split.view)?.placeholderString==L("search"),"search placeholder follows language")
        pressFind(win)
        check(searchField(split.view)?.currentEditor() != nil,"Cmd+F focuses the saved PC search in Connections")
        win.makeFirstResponder(nil)
        await snapshot("language-de")
        applyLanguage("ru")
    }
    func preview(){
        Task{@MainActor in
            if ProcessInfo.processInfo.environment["WINVELA_ACTIVATE"]=="1" {NSApp.activate(ignoringOtherApps:true)}
            win.appearance=NSAppearance(named:.aqua)
            win.setFrame(NSRect(x:95,y:78,width:992,height:762),display:true)
            await delay(0.65)
            if ProcessInfo.processInfo.environment["WINVELA_ONLY_MCP"]=="1" {
                await checkMCP()
                NSApp.terminate(nil)
                return
            }
            if ProcessInfo.processInfo.environment["WINVELA_ONLY_INVITATION"]=="1" {
                let source=URL(fileURLWithPath:directory).appendingPathComponent("Example.msrcIncident")
                // FreeRDP's public TestCommonAssistance vector, also used by the C loopback test.
                let xml="<UPLOADINFO TYPE=\"Escalated\"><UPLOADDATA USERNAME=\"Studio\" LHTICKET=\"\(String(repeating:"0",count:32))\" PassStub=\"e4=3CiFuM6h2qH\" DtStart=\"\(Int(Date().timeIntervalSince1970)-1)\" DtLength=\"60\" RCTICKETENCRYPTED=\"1\" /></UPLOADINFO>"
                try! Data(xml.utf8).write(to:source)
                let initial=m.computers
                for lang in ["ru","en","de"] {
                    applyLanguage(lang)
                    win.appearance=NSAppearance(named:lang=="en" ? .darkAqua:.aqua)
                    reviewInvitation(source)
                    await delay()
                    check(m.invitation?.sender=="Studio" && win.attachedSheet != nil,"invitation sheet "+lang)
                    if let sheet=win.attachedSheet {await snapshot("invitation-"+lang,window:sheet)}
                    m.invitation=nil
                    await delay()
                    check(win.attachedSheet==nil && m.computers==initial && m.sessions.isEmpty,"no saved profile or remote session")
                }
                if let pin=ProcessInfo.processInfo.environment["WINVELA_RA_PREVIEW_PIN"] {
                    let invitation=try! AssistanceInvitation(file:source)
                    let endpoint=AssistanceInvitation.Endpoint("127.0.0.1",33968,transportSessionID:1440550163)!
                    let details=AssistanceInvitation.Details(endpoints:[endpoint],fingerprint:pin,sessionID:"fixture")
                    applyLanguage("ru")
                    let content=NSHostingController(rootView:InvitationView.example(invitation,details))
                    let sample=NSWindow(contentViewController:content)
                    sample.isReleasedWhenClosed=false
                    win.beginSheet(sample,completionHandler:nil)
                    await delay()
                    await snapshot("invitation-view-ru",window:sample)
                    win.endSheet(sample)
                    await delay()
                    let viewer=try! AssistanceViewer(invitation,details,endpoint,"4X638PTVZTKZ")
                    showViewer(viewer)
                    for _ in 0..<50 {
                        if viewer.image != nil || viewer.finished {break}
                        await delay(0.1)
                    }
                    check(viewer.image?.width==1280 && viewer.image?.height==800,"permission-gated local frame in viewer")
                    if ProcessInfo.processInfo.environment["WINVELA_RA_TEST_CONTROL"]=="1" {
                        check(viewer.canRequest && viewer.input==nil,"no input surface before separate approval")
                        viewer.requestControl()
                        for _ in 0..<40 {
                            if viewer.input?.window != nil && viewer.phase==WV_RC_ACTIVE {break}
                            await delay(0.1)
                        }
                        check(viewer.input?.window != nil && !viewer.canRequest,"one control surface on approval")
                        if let input=viewer.input,let window=input.window {
                            for size in [NSSize(width:960,height:600),NSSize(width:520,height:640)] {
                                window.setContentSize(size)
                                await delay(0.25)
                                let b=input.bounds
                                check(b.height>0 && abs(b.width/b.height-1.6)<0.01,"input fits the image after resize")
                                let center=NSPoint(x:b.midX,y:b.midY)
                                let hit=window.contentView?.hitTest(input.convert(center,to:window.contentView?.superview))
                                check(hit===input,"control receives hits over the image")
                                let pixel=input.remotePixel(at:center)
                                check(pixel?.0==640 && pixel?.1==400 && input.remotePixel(at:NSPoint(x:-1,y:0))==nil,"desktop coordinates exclude margins")
                            }
                            let grant=viewer.stamp
                            viewer.send(grant,0,0x9000,640,400)
                            viewer.send(grant,0,0x1000,640,400)
                            await delay(0.2)
                            viewer.endControl()
                            for _ in 0..<40 {
                                if viewer.canRequest && input.window==nil {break}
                                await delay(0.1)
                            }
                            viewer.send(grant,0,0x9000,640,400)
                            check(viewer.canRequest && input.window==nil && viewer.image != nil,"hand-back removes input and keeps viewing")
                        }
                    }
                    viewer.close()
                    await delay()
                    check(viewer.image==nil && viewers.isEmpty && m.computers==initial && m.sessions.isEmpty,"viewer close clears frame and leaves profiles intact")
                }
                NSApp.terminate(nil)
                return
            }
            if ProcessInfo.processInfo.environment["WINVELA_ONLY_SSH"]=="1" {
                await checkSSH()
                NSApp.terminate(nil)
                return
            }
            await snapshot("empty")
            await checkWaitingLayout()
            checkCertificatePrompts()
            let base=FileManager.default.temporaryDirectory
            check(Self.profileDirectory(in:base)==base.appendingPathComponent("Winvela",isDirectory:true),"Winvela library path")
            check(!m.pc.audio.playback && !m.pc.audio.microphone && !m.pc.audio.live,"audio and live channels are off by default")
            check(Microphone.decision(enabled:false,status:.authorized) == .disabled &&
                  Microphone.decision(enabled:true,status:.notDetermined) == .ask &&
                  Microphone.decision(enabled:true,status:.authorized) == .allowed &&
                  Microphone.decision(enabled:true,status:.denied) == .denied &&
                  Microphone.decision(enabled:true,status:.restricted) == .denied,"microphone requires both per-PC opt-in and macOS consent")
            let previous=m.pc
            m.pc.audio.playback=true
            m.pc.audio.microphone=true
            m.pc.host="another.invalid"
            check(!m.pc.audio.playback && !m.pc.audio.microphone,"changing host resets both audio options")
            m.pc=previous
            var entries=[PC(name:"Design workstation",host:"studio.example",user:"OFFICE\\demo",folder:"Office",scale:150),
                         PC(name:"Build server",host:"dev.example",user:"demo",folder:"Office",scale:125,fit:false),
                         PC(name:"Living room PC",host:"home.example",user:"demo",folder:"Home"),
                         PC(name:"Test lab",host:"lab.example",user:"test")]
            for group in ["Office","Home"]{
                m.absorb(m.call(["op":"folder","name":group]))
            }
            for (i,p) in entries.enumerated(){
                m.pc=p
                m.save()
                entries[i]=m.pc
            }
            check(m.computers.count==4 && m.folders.count==2,"saved profiles")
            check(m.computers.allSatisfy{!$0.audio.playback && !$0.audio.microphone},"new profiles request no audio")
            m.select(entries[0])
            m.pc.audio.playback=true
            m.save()
            check(m.computers.filter{$0.audio.playback}.map{$0.id}==[entries[0].id] &&
                  !m.pc.audio.microphone,"playback is opt-in for just the selected PC")
            m.pc.audio.playback=false
            m.pc.audio.live=true
            m.save()
            check(m.computers.allSatisfy{!$0.audio.playback},"playback can be switched off again")
            check(m.computers.filter{$0.audio.live}.map{$0.id}==[entries[0].id],"live audio is a per-PC setting")
            await delay()
            await snapshot("audio-options")
            m.pc.audio.live=false
            m.save()
            await delay()
            await snapshot("light")
            applyLanguage("en")
            await delay(0.5)
            await snapshot("connections-en")
            win.appearance=NSAppearance(named:.darkAqua)
            await delay(0.55)
            await snapshot("connections-dark-en")
            win.appearance=NSAppearance(named:.aqua)
            applyLanguage("ru")
            await delay(0.45)
            await checkLanguages()
            win.appearance=NSAppearance(named:.darkAqua)
            await delay()
            await snapshot("dark")
            m.search="dev"
            await delay(0.2)
            win.setFrame(NSRect(x:95,y:78,width:804,height:660),display:true)
            await delay()
            await snapshot("compact")
            m.search=""
            await delay(0.2)
            win.setFrame(NSRect(x:95,y:78,width:992,height:762),display:true)
            m.stage(Reply(items:[entries[0],PC(id:"example",name:"Новый компьютер",host:"remote.example")]),windows:false)
            check(m.review?.duplicates==1,"deduplicated import")
            await delay()
            m.review=nil
            await delay()
            await loopback("Рабочий компьютер",true)
            await delay(0.85)
            checkRemoteFind(area)
            await testClipboard()
            await testFileClipboard()
            if #available(macOS 26.0,*) {
                check(area.bubble is NSGlassEffectView && area.controls is NSGlassEffectView && area.drawer is NSGlassEffectView,"NSGlassEffectView")
            }
            print("frames",area.bubble.frame,area.bubbleControl.frame,area.stack.frame,area.canvas.remoteSize)
            let event=NSEvent.mouseEvent(with:.mouseMoved,location:area.canvas.convert(CGPoint(x:450,y:210),to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,eventNumber:0,clickCount:0,pressure:0)!
            area.canvas.mouseMoved(with:event)
            check(area.canvas.lastPoint.0 == 900 && area.canvas.lastPoint.1 == 420,"Retina mouse mapping")
            await delay(0.16)
            await snapshot("button")
            let origin=CGPoint(x:area.bubble.frame.midX,y:area.bubble.frame.midY)
            let dest=CGPoint(x:282,y:116)
            let hit=area.view.hitTest(area.view.convert(origin,to:area.view.superview))
            check(hit === area.bubbleControl,"native button hit testing")
            @MainActor func mouse(_ type:NSEvent.EventType,_ p:CGPoint){
                let at=area.view.convert(p,to:nil)
                let e=NSEvent.mouseEvent(with:type,location:at,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
                win.sendEvent(e)
            }
            mouse(.leftMouseDown,origin)
            mouse(.leftMouseDragged,dest)
            mouse(.leftMouseUp,dest)
            check(abs(area.bubble.frame.minX-260)<1 && !area.showing && area.canvas.buttons.isEmpty,"drag through NSWindow")
            let point=area.canvas.lastPoint
            mouse(.leftMouseDown,CGPoint(x:170,y:140))
            check(!area.canvas.buttons.isEmpty,"press in Windows")
            mouse(.leftMouseDragged,dest)
            mouse(.leftMouseUp,dest)
            check(area.canvas.buttons.isEmpty && area.canvas.lastPoint != point && !area.showing,"release Windows drag above bubble")
            mouse(.leftMouseDown,dest)
            mouse(.leftMouseUp,dest)
            await delay()
            check(!area.controls.isHidden && area.bubble.isHidden,"panel opens")
            print("controls",area.stack.arrangedSubviews.map{$0.frame})
            let activeID=area.canvas.id
            check(m.session(activeID)?.audio==12 && area.speaker.isEnabled && area.microphone.isEnabled,
                  "live audio connects with both devices off")
            area.speaker.performClick(nil)
            check(m.session(activeID)?.audio==13 && !m.pc.audio.playback,"panel changes live sound only")
            area.microphone.performClick(nil)
            check(m.session(activeID)?.audio==13,"denied mic leaves sound and connection intact")
            check(m.call(["op":"audio","id":activeID,"channel":"mic","enabled":true]).error != nil,
                  "core rejects enabling input without consent")
            await delay(0.15)
            await snapshot("panel")
            let actions=area.stack.arrangedSubviews.compactMap{$0 as? SessionBarButton}.filter{!$0.isHidden}
            check(area.typingButton.isHidden && actions.count==10 && !area.textMode.isHidden && area.hideButton.image==nil && area.hideButton.title==L("hide"),
                  "toolbar uses one text-only Hide action")
            @MainActor func hover(_ button:NSButton,_ inside:Bool){
                let at=button.convert(NSPoint(x:button.bounds.midX,y:button.bounds.midY),to:nil)
                let event=NSEvent.enterExitEvent(with:inside ? .mouseEntered:.mouseExited,location:at,
                    modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,
                    context:nil,eventNumber:0,trackingNumber:0,userData:nil)!
                if inside {button.mouseEntered(with:event)}else{button.mouseExited(with:event)}
            }
            let remotePoint=area.canvas.lastPoint
            let frames=actions.map{$0.frame}
            for button in actions {
                check(button.trackingAreas.contains{$0.owner as? SessionBarButton === button &&
                    $0.options.contains([.mouseEnteredAndExited,.inVisibleRect])},"toolbar tracks its visible button bounds")
                hover(button,true)
                check(button.showsHover==button.isEnabled,"only enabled actions show hover")
                hover(button,false)
                check(!button.showsHover,"hover clears on exit")
            }
            check(remotePoint==area.canvas.lastPoint && area.canvas.buttons.isEmpty &&
                  frames==actions.map{$0.frame},"hover preserves remote pointer and toolbar layout")
            check(actions.allSatisfy{$0.hoverRect.height==30 && (!$0.title.isEmpty || $0.hoverRect.width==30)},
                  "hover height is independent of symbol alignment")
            area.pin.isEnabled=false
            hover(area.pin,true)
            check(!area.pin.showsHover,"disabled pin has no hover")
            hover(area.pin,false)
            area.pin.isEnabled=true
            let oldAppearance=win.appearance
            let surface=NSView(frame:area.view.bounds)
            surface.wantsLayer=true
            area.view.addSubview(surface,positioned:.below,relativeTo:area.controls)
            win.appearance=NSAppearance(named:.aqua)
            surface.layer?.backgroundColor=NSColor(srgbRed:0.92,green:0.94,blue:0.98,alpha:1).cgColor
            await delay(0.75)
            hover(area.hideButton,true)
            await delay(0.15)
            await snapshot("hover-hide",toolbarOnly:true)
            hover(area.hideButton,false)
            hover(area.textMode,true)
            check(area.textMode.showsHover,"keyboard menu highlights on hover")
            await delay(0.1)
            await snapshot("hover-switch",toolbarOnly:true)
            hover(area.textMode,false)
            await delay(0.15)
            win.appearance=NSAppearance(named:.darkAqua)
            surface.layer?.backgroundColor=NSColor(srgbRed:0.03,green:0.15,blue:0.22,alpha:1).cgColor
            await delay(0.75)
            hover(area.textMode,true)
            await delay(0.15)
            await snapshot("hover-text",toolbarOnly:true)
            hover(area.textMode,false)
            await delay(0.1)
            await snapshot("hover-clear",toolbarOnly:true)
            surface.removeFromSuperview()
            win.appearance=oldAppearance
            let old=win.frame
            win.setFrame(NSRect(x:80,y:90,width:650,height:556),display:true)
            await delay(0.65)
            check(area.hideButton.title==L("hide") && area.hideButton.image==nil,"text-only Hide in a narrow session")
            hover(area.pin,true)
            await delay(0.2)
            await snapshot("narrow")
            await snapshot("hover-pin",toolbarOnly:true)
            hover(area.pin,false)
            applyLanguage("fr")
            await delay(0.2)
            await snapshot("narrow-fr")
            for (code,_) in Language.supported {
                applyLanguage(code)
                area.view.layoutSubtreeIfNeeded()
                check(area.hideButton.title==L("hide") && area.hideButton.image==nil &&
                      area.textMode.title.isEmpty && area.textMode.image != nil &&
                      area.textMode.frame.width+1>=area.textMode.intrinsicContentSize.width &&
                      area.textMode.selectedMode.state == .on &&
                      actions.allSatisfy{$0.frame.width+1 >= $0.intrinsicContentSize.width && $0.frame.minX>=0 &&
                          $0.frame.maxX <= area.stack.bounds.width+1},
                      "narrow toolbar fits "+code)
            }
            applyLanguage("ru")
            win.setFrame(old,display:true)
            await delay(0.65)
            area.togglePin()
            await delay(0.9)
            let size=area.canvas.remoteSize
            check(size.height>0 && area.canvas.frame.minY==56,"pin and resize")
            hover(area.hideButton,true)
            area.hideButton.performClick(nil)
            await delay(0.9)
            check(!area.hideButton.showsHover && !area.pinned,"Hide clears hover and unpins")
            check(!area.bubble.isHidden && area.controls.isHidden,"hide")
            if ProcessInfo.processInfo.environment["WINVELA_NO_DISP"] == nil {
                check(area.canvas.remoteSize.height>size.height,"RDP Display Control")
            }
            library()
            await delay()
            await checkVNC(alongside:activeID)
            await loopback("Сервер разработки",false)
            await delay()
            check(m.sessions.count==2 && area.canvas.remoteSize.width==1280,"parallel fixed session")
            check(!area.speaker.isHidden && !area.microphone.isHidden && !area.speaker.isEnabled && !area.microphone.isEnabled &&
                  m.session(activeID)?.audio==13 && m.current?.audio==0,"economy session keeps both channels off")
            check(area.canvas.clipboard.status==1,"no clipboard forwarding to second session")
            area.openPanel()
            area.canvas.send(1,30,1)
            area.canvas.keys.insert(30)
            area.toggleDrawer()
            check(area.canvas.keys.isEmpty && !area.canvas.enabled,"release keyboard before drawer")
            await delay()
            await snapshot("drawer")
            let a=m.sessions[0].id,b=m.sessions[1].id
            showSession(a)
            await delay()
            check(m.active==a && area.canvas.texture != nil,"switch and refresh")
            await testContextFile()
            await testWindows(a,b)
            stop(a)
            await delay()
            check(m.sessions.isEmpty && m.active==nil,"disconnect")
            await testProfileWindows()
            await checkSSH()
            NSApp.terminate(nil)
        }
    }
}
#endif
