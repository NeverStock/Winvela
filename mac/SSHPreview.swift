#if PREVIEW
import AppKit
import SwiftTerm
import os

extension Application {
    private func typeKey(_ text:String, _ code:UInt16, in view:TerminalView) {
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,
            context:nil,characters:text,charactersIgnoringModifiers:text,isARepeat:false,keyCode:code)!
        view.keyDown(with:event)
    }

    private func checkTypingPreview(_ console:SSHConsole) async {
        let view=console.previewTerminal
        let preview=console.typingPreview
        check(!area.typingButton.isHidden && preview.enabled,"SSH typing preview starts enabled")
        console.focus()
        typeKey("a",0,in:view)
        check(preview.visibleText.isEmpty,"first character waits for SSH echo")
        await delay(0.15)
        let before=view.getBufferAsData()
        typeKey("b",11,in:view)
        typeKey("c",8,in:view)
        check(preview.visibleText=="bc" && before==view.getBufferAsData(),
              "subsequent keys are visible before loopback SSH replies, outside the scrollback")
        await delay(0.2)
        check(preview.visibleText.isEmpty && view.getBufferAsData().range(of:Data("abc".utf8)) != nil,
              "SSH replies replace the preview")
        view.send(txt:"\r\n")
        await delay(0.12)
        area.toggleTypingPreview()
        check(!preview.enabled && area.typingButton.toolTip==L("enableTypingPreview"),"per-session preview switch")
        area.toggleTypingPreview()

        // Drive an independent PTY view so we can split, mask or withhold
        // server replies without changing any user session or pasteboard.
        var sent=Data()
        let probe=SSHConsole(send:{sent.append($0);return true},resize:{_,_ in})
        probe.frame=console.frame
        area.view.addSubview(probe)
        probe.layoutSubtreeIfNeeded()
        probe.focus()
        defer {probe.finish();probe.removeFromSuperview();console.focus()}
        let term=probe.previewTerminal, overlay=probe.typingPreview
        term.suspendsRenderingWhenNotVisible=false
        await delay(0.08)
        func reply(_ text:String) {probe.receive(Data(text.utf8))}
        func key(_ text:String,_ code:UInt16) {typeKey(text,code,in:term)}
        reply("Test> ")
        key("a",0)
        reply("\u{1b}[32ma\u{1b}[0m")
        key("b",11)
        key("c",8)
        check(sent==Data("abc".utf8) && overlay.visibleText=="bc","ANSI echo and rapid typing")
        await delay(0.1)
        await snapshot("ssh-typing")
        reply("b")
        check(overlay.visibleText=="c","partial replies keep only unmatched characters")
        reply("c")
        check(overlay.visibleText.isEmpty && term.getBufferAsData().range(of:Data("Test> abc".utf8)) != nil,
              "only one copy of confirmed text")
        term.send(txt:"\r")
        reply("\r\n> ")
        key("a",0)
        key("b",11)
        key("c",8)
        check(overlay.visibleText.isEmpty,"a burst stays hidden until the first reply")
        reply("a")
        check(overlay.visibleText=="bc","the first confirmed key releases the rest of the burst")
        reply("bc")
        check(overlay.visibleText.isEmpty,"one reply can acknowledge multiple keys")
        key("x",7)
        reply("*")
        key("d",2)
        check(overlay.visibleText.isEmpty,"mismatched echo revokes confirmation")
        reply("d")
        key("s",1)
        check(overlay.visibleText=="s","preview resumes after another exact echo")
        term.send(txt:"\r")
        reply("\r\nPassword: ")
        key("*",28)
        reply("*")
        key("x",7)
        check(overlay.visibleText.isEmpty,"a password mask cannot confirm echo")
        reply("\r\nPassword: ")
        for _ in 0..<5 {
            key("x",7)
            check(overlay.visibleText.isEmpty,"no preview with echo disabled")
        }
        reply("\r\n> ")
        key("ф",0)
        let bytes=Data("ф".utf8)
        probe.receive(bytes.prefix(1))
        probe.receive(bytes.suffix(1))
        key("ы",1)
        check(overlay.visibleText=="ы","Cyrillic input with a fragmented UTF-8 echo")
        reply("ы")
        term.send(txt:"paste")
        key("a",0)
        check(overlay.visibleText.isEmpty,"paste cancels preview")
        reply("a")
        key("b",11)
        check(overlay.visibleText=="b","preview before timeout")
        await delay(0.46)
        check(overlay.visibleText.isEmpty,"stale preview expires")
        key("a",0)
        reply("a")
        key("b",11)
        reply("\u{1b}[D")
        check(overlay.visibleText.isEmpty,"cursor motion cancels preview")
        reply("\r\n> ")
        key("a",0)
        reply("a")
        key("b",11)
        term.send(txt:"\r")
        check(overlay.visibleText.isEmpty,"Enter clears preview before any reply")
        reply("\r\n> ")
        key("a",0)
        check(overlay.visibleText.isEmpty,"each new line requires its own echo")
        reply("a")
        key("b",11)
        check(overlay.visibleText=="b","second line confirms independently")
        console.focus()
        check(overlay.visibleText.isEmpty,"changing focus clears the preview")
        probe.focus()
        overlay.enabled=false
        key("a",0)
        reply("a")
        key("b",11)
        check(overlay.visibleText.isEmpty,"disabled preview stays off after an echo")
        overlay.enabled=true
        reply("\u{1b}[?1049h")
        key("a",0)
        reply("a")
        key("b",11)
        check(overlay.visibleText.isEmpty,"no preview on alternate screen")
    }

    // Only the disposable loopback echo fixture uses this path. No keystrokes
    // or terminal output are logged. The callback measures draw completion,
    // which can precede presentation on the physical display.
    private func measureEcho(_ console: SSHConsole) async {
        let terminal = console.previewTerminal
        terminal.suspendsRenderingWhenNotVisible = false
        await delay(0.12)
        print("SSH benchmark visible:", win.occlusionState.contains(.visible), "Metal:", terminal.isUsingMetalRenderer)
        let times = OSAllocatedUnfairLock(initialState: (received: UInt64(0), rendered: UInt64(0)))
        console.previewReceived = {
            times.withLock { if $0.received == 0 { $0.received = DispatchTime.now().uptimeNanoseconds } }
        }
        TerminalView.onFramePresented = {
            times.withLock {
                if $0.received > 0 && $0.rendered == 0 { $0.rendered = DispatchTime.now().uptimeNanoseconds }
            }
        }
        defer {
            TerminalView.onFramePresented = nil
            console.previewReceived = nil
        }
        var samples = [(Double, Double)]()
        let sequence = "0123456789abcdefghijklmnopqrstuvwxyzABCD"
        for (i, character) in sequence.enumerated() {
            // Mix short bursts with pauses long enough for the display link to idle.
            await delay(i.isMultiple(of: 5) ? 0.18 : 0.013 + Double(i % 9) * 0.002)
            times.withLock { $0 = (0, 0) }
            let start = DispatchTime.now().uptimeNanoseconds
            terminal.send(txt: String(character))
            for _ in 0..<300 {
                if times.withLock({ $0.rendered != 0 }) { break }
                await delay(0.002)
            }
            let (received, rendered) = times.withLock { $0 }
            guard rendered >= received, received >= start else {
                print("received", received, "rendered", rendered, "frames", terminal.diagnostics.frames, "renders", terminal.diagnostics.renders)
                fflush(stdout)
                check(false, "SSH echo and frame completion (keep the preview visible)")
                return
            }
            samples.append((Double(received - start)/1e6, Double(rendered - received)/1e6))
        }
        check(terminal.getBufferAsData().range(of: Data(sequence.utf8)) != nil,
              "single keystrokes reach the terminal in sequence")
        for (label, values) in [("echo", samples.map(\.0)), ("draw", samples.map(\.1)),
                                ("total", samples.map { $0.0 + $0.1 })] {
            let sorted = values.sorted()
            print("SSH \(label) ms, n=\(values.count)", String(format:"p50 %.2f p95 %.2f max %.2f",
                sorted[(sorted.count-1)/2], sorted[(sorted.count*95-1)/100], sorted.last!))
        }
    }

    func checkSSH() async {
        let environment=ProcessInfo.processInfo.environment
        guard let port=environment["WINVELA_TEST_SSH_PORT"],let fp=environment["WINVELA_TEST_SSH_FP"],
              let key=environment["WINVELA_TEST_SSH_KEY"],let locked=environment["WINVELA_TEST_SSH_LOCKED_KEY"] else{return}
        library()
        m.pc=PC(name:"Studio",host:"127.0.0.1",user:"other",remember:true)
        m.password="sample"
        m.selectProtocol(.ssh)
        check(m.pc.port=="22" && !m.pc.remember && m.pc.user.isEmpty && m.password.isEmpty,
              "SSH profile resets RDP password and login")
        m.pc.user="unit"
        await delay(0.3)
        await snapshot("ssh-editor")
        m.pc.port=port
        m.password="sample"
        m.selectKeyLogin(true)
        check(m.pc.privateKey=="" && m.password.isEmpty,"key login discards transient password")
        m.save()
        check(m.isError && m.pc.id.isEmpty,"empty key choice cannot save a password profile")
        m.pc.privateKey=locked
        m.passphrase="fixture phrase"
        m.selectKeyLogin(false)
        check(m.passphrase.isEmpty && m.password.isEmpty,"passphrase is never reused as a password")
        m.selectKeyLogin(true)
        m.pc.privateKey=locked
        m.save()
        let saved=m.pc
        check(m.saved?.privateKey==locked && !m.hasPassword,"SSH profile restores selected key")
        await delay(0.25)
        await snapshot("ssh-key-editor")
        m.passphrase="fixture phrase"
        m.save(connect:true)
        check(m.passphrase.isEmpty,"SSH passphrase cleared after submitting")
        for _ in 0..<100 where area.secure?.console==nil {await delay(0.08)}
        guard let id=m.active,let terminal=area.secure?.console else{check(false,"SSH active "+m.notice);return}
        await delay()
        check(m.pins[saved.id]==fp && m.session(id)?.state=="active","SSH server key matches independent SHA256 fingerprint")
        check(area.winKey.isHidden && area.attention.isHidden && area.speaker.isHidden &&
              area.textMode.isHidden && !area.canvas.enabled && inputCanvas==nil,"SSH isolates desktop shortcuts and clipboard")
        if environment["WINVELA_TEST_SSH_TIMING"] == "1" {
            await measureEcho(terminal)
            stop(id)
            return
        }
        await checkTypingPreview(terminal)
        let text="Терминал Winvela\r\n"
        let view = terminal.previewTerminal
        let before = view.getBufferAsData()
        view.send(txt: text)
        // No main-queue delivery has run yet, so nothing may be echoed locally.
        check(view.getBufferAsData() == before, "SSH input stays hidden until the server replies")
        await delay()
        await snapshot("ssh-terminal")
        terminal.selectEverything()
        check(terminal.selectedText?.contains("Winvela SSH ready")==true &&
              terminal.selectedText?.contains("Терминал Winvela")==true,"PTY displays remote UTF-8 on Mac")
        area.toggleTypingPreview()
        detach(id)
        await delay(0.2)
        check(windows[id]?.desktop.secure?.console===terminal && m.session(id)?.state=="active","SSH terminal survives moving to another window")
        check(!terminal.typingPreview.enabled && windows[id]?.desktop.typingButton.toolTip==L("enableTypingPreview"),
              "typing preference follows the detached session")
        m.pc=PC(name:"Studio",host:"127.0.0.1")
        m.selectProtocol(.sftp)
        m.pc.port=port
        m.pc.user="unit"
        m.selectKeyLogin(true)
        m.pc.privateKey=key
        m.save()
        let sftp=m.pc
        check(saved.id != sftp.id && m.pins[sftp.id]==fp && !sftp.matches(saved),"SFTP shares host trust and keeps its own profile")
        m.save(connect:true)
        for _ in 0..<100 where area.secure?.files?.previewPath != "/" {await delay(0.08)}
        guard let filesID=m.active,let browser=area.secure?.files else{check(false,"SFTP active "+m.notice);return}
        check(area.typingButton.isHidden,"SFTP hides the typing preview switch")
        check(browser.previewNames.contains("hello.txt") && browser.previewNames.contains("folder"),"SFTP listing")
        await snapshot("sftp-browser")
        browser.previewOpen("folder")
        for _ in 0..<60 where browser.previewPath != "/folder" {await delay(0.05)}
        check(browser.previewPath=="/folder","SFTP folder navigation")
        let folder=URL(fileURLWithPath:directory,isDirectory:true)
        let src=folder.appendingPathComponent("отчёт.txt")
        let dest=folder.appendingPathComponent("downloads",isDirectory:true)
        try! FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
        let bytes=Data(String(repeating:"Проверка передачи SFTP\n",count:8192).utf8)
        try! bytes.write(to:src,options:.withoutOverwriting)
        let tree=folder.appendingPathComponent("Архив",isDirectory:true)
        let extra=folder.appendingPathComponent("notes.txt")
        let empty="資料/empty"
        let nested="資料/проба.txt"
        try! FileManager.default.createDirectory(at:tree.appendingPathComponent(empty),withIntermediateDirectories:true)
        try! bytes.write(to:tree.appendingPathComponent(nested),options:.withoutOverwriting)
        try! Data().write(to:extra,options:.withoutOverwriting)
        let items=[src,tree,extra]
        browser.previewUpload(items)
        for _ in 0..<160 where browser.previewPath==nil {await delay(0.05)}
        check(browser.previewSelect(items.map(\.lastPathComponent)),"SFTP multiple selection survives sorting")
        await snapshot("sftp-selection")
        browser.previewDownload(dest)
        for _ in 0..<160 where browser.previewPath==nil {await delay(0.05)}
        check((try? Data(contentsOf:dest.appendingPathComponent(src.lastPathComponent)))==bytes,"SFTP download matches upload")
        let restored=dest.appendingPathComponent(tree.lastPathComponent)
        check((try? Data(contentsOf:restored.appendingPathComponent(nested)))==bytes &&
              (try? Data(contentsOf:dest.appendingPathComponent(extra.lastPathComponent)))==Data() &&
              (try? FileManager.default.contentsOfDirectory(atPath:restored.appendingPathComponent(empty).path))==[],
              "SFTP batch includes complete folder, empty subfolder and empty file")
        stop(filesID)
        moveSession(id)
        await delay(0.2)
        check(area.secure?.console===terminal && m.session(id)?.state=="active","closing SFTP leaves SSH running")
        stop(id)
        check(sshPanels.isEmpty && area.secure==nil,"releases parked SSH views")
        if let vncPort=environment["WINVELA_TEST_SSH_VNC_PORT"] {
            var route=saved
            route.privateKey=key
            m.pc=route
            m.save()
            m.pc=PC(kind:.vnc,name:"Studio (VNC)",host:route.host,port:vncPort,sshTunnel:route.id)
            m.save()
            check(m.saved?.sshTunnel==route.id && m.pc.kind == .vnc,"VNC stores the SSH profile reference")
            await delay(0.2)
            await snapshot("vnc-ssh-editor")
            m.password="sample"
            m.save(connect:true)
            for _ in 0..<100 where area.canvas.texture==nil || m.current?.state != "active" {await delay(0.06)}
            guard let vnc=m.active else{check(false,"VNC over SSH "+m.notice);return}
            check(m.current?.transport=="VNC (SSH)" && area.canvas.remoteSize==CGSize(width:960,height:600),
                  "SSH tunnel delivers VNC frames to Metal")
            vc_text(m.core,vnc,"x")
            for _ in 0..<50 where m.session(vnc) != nil { await delay(0.05) }
            check(m.session(vnc)==nil,"tunneled keyboard input and peer close")
        }
        m.pc=PC()
    }
}
#endif
