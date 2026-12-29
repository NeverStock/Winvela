#if PREVIEW
import AppKit
// Local sample server, a throwaway preferences suite and a fresh library.
// No automation switches or auto-approval hooks in the release build.
extension Application {
    // Exercise actual AppKit actions with disposable peers. An approval callback
    // only replies to its socket and must never fire twice or while still visible.
    func checkAgentApproval() async {
        let request=AgentRequest(client:"test",agent:"Local test",name:"winvela_request_connection",
                                 pid:getpid(),arguments:.init())
        for mode in ["cancel","escape","close","disconnect","late","allow"] {
            var pair=[Int32](repeating:-1,count:2)
            check(socketpair(AF_UNIX,SOCK_STREAM,0,&pair)==0,"approval test peer")
            defer {Darwin.close(pair[1])}
            let call=AgentCall(request,pair[0])
            var approvals=0
            let panel=agents.previewConnectionPrompt(call) { [weak self] in
                self?.check(!NSApp.windows.contains{$0 is AgentApproval && $0.isVisible},"approval closed before connection")
                approvals+=1
                call.finish(["approved":true])
            }
            guard let panel else {check(false,"missing approval");return}
            check(panel.sheetParent==nil && win.attachedSheet==nil && panel.isVisible &&
                  panel.allowButton.keyEquivalent.isEmpty && !panel.alwaysButton.isEnabled,
                  "unverified client can only get one-time approval")
            switch mode {
            case "cancel":panel.cancelButton.performClick(nil)
            case "escape":panel.cancelOperation(nil)
            case "close":panel.performClose(nil)
            case "disconnect":
                Darwin.shutdown(pair[1],SHUT_RDWR)
                for _ in 0..<25 where panel.isVisible {await delay(0.05)}
            case "late":
                panel.allowButton.performClick(nil)
                Darwin.shutdown(pair[1],SHUT_RDWR)
            default:panel.allowButton.performClick(nil)
            }
            check(!panel.isVisible && win.attachedSheet==nil,"approval dismissed on "+mode)
            panel.allowButton.performClick(nil)
            await delay(0.05)
            check(!call.pending && approvals == (mode=="allow" ? 1:0),"one decision on "+mode)
        }
    }

    func checkRememberedApprovals() async {
        let client=AgentClient(identifier:"Test",team:"Example",executable:"/test/client")
        let other=AgentClient(identifier:"Test",team:"Other",executable:"/test/client")
        func exercise(_ mode:String,_ action:AgentPermission.Action,_ scope:String,_ caller:AgentClient?) async {
            var pair=[Int32](repeating:-1,count:2)
            check(socketpair(AF_UNIX,SOCK_STREAM,0,&pair)==0,"permission test peer")
            defer {Darwin.close(pair[1])}
            let request=AgentRequest(client:UUID().uuidString,agent:"Test",name:"winvela_request_connection",
                                     pid:getpid(),arguments:.init())
            let call=AgentCall(request,pair[0],client:caller)
            var accepted=false
            let panel=agents.previewConnectionPrompt(call,action:action,scope:scope) {
                accepted=true
                call.finish(["approved":true])
            }
            check((panel==nil)==(mode=="saved"),"approval scope "+mode+" "+action.rawValue)
            if let panel {
                check(panel.alwaysButton.isEnabled==(caller != nil) && panel.alwaysButton.keyEquivalent.isEmpty,
                      "only verified clients and explicit clicks can save a decision")
                switch mode {
                case "remember":panel.alwaysButton.performClick(nil)
                case "once":panel.allowButton.performClick(nil)
                case "late":
                    panel.alwaysButton.performClick(nil)
                    Darwin.shutdown(pair[1],SHUT_RDWR)
                default:panel.performClose(nil)
                }
            }
            await delay(0.05)
            check(accepted==["remember","once","saved"].contains(mode),"decision "+mode)
        }
        await exercise("once",.connect,"A",client)
        await exercise("late",.connect,"A",client)
        check(agents.remembered.isEmpty,"once and cancelled requests create no rules")
        for action in [AgentPermission.Action.list,.connect,.control] {
            await exercise("remember",action,"A",client)
            await exercise("saved",action,"A",client)
            await exercise("deny",action,"B",client)
            await exercise("deny",action,"A",other)
            await exercise("deny",action,"A",nil)
        }
        check(agents.remembered.count==3 && AgentBridge(app:self).remembered==agents.remembered,
              "independent permissions survive a reload")
        agents.resetPermissions()
        check(AgentBridge(app:self).remembered.isEmpty,"reset clears persisted permissions")
        await exercise("deny",.connect,"A",client)
    }

    func checkMCP() async {
        let root=URL(fileURLWithPath:directory)
        func signal(_ name:String) {try! Data().write(to:root.appendingPathComponent(name))}
        func waitFor(_ name:String) async {
            for _ in 0..<500 {
                if FileManager.default.fileExists(atPath:root.appendingPathComponent(name).path) {return}
                await delay(0.05)
            }
            check(false,"MCP driver timeout "+name)
        }
        agents.start()
        check(!agents.enabled && agents.shared.isEmpty && m.computers.isEmpty,"agent access defaults off")
        m.pc=PC(name:"Private",host:"127.0.0.1",port:"33967",user:"private-login")
        m.save()
        await loopback("Studio",false)
        let profile=m.pc
        agents.setEnabled(true)
        check(agents.enabled,"local MCP socket")
        await checkAgentApproval()
        await checkRememberedApprovals()
        agents.share(profile,true)
        var edited=profile
        edited.host="example.invalid"
        check(agents.includes(profile) && !agents.includes(edited),"permission tied to destination")
        let prefs=openPreferences(win)
        prefs.agentSettings()
        await delay(0.35)
        if let sheet=prefs.attachedSheet {
            await snapshot("mcp-settings",window:sheet)
            prefs.endSheet(sheet)
        } else {check(false,"MCP Settings sheet")}
        await delay(0.25)
        prefs.performClose(nil)
        front(win)
        check(agents.previewStopButton==nil && agents.previewStopCommand?.isHidden==true,"no MCP indicator before approval")
        agents.simulateDecision=false
        signal("ready")
        await waitFor("accept")
        agents.simulateDecision=true
        signal("allowed")
        await waitFor("controlled")
        if let grant=agents.grant {
            check(m.clipboard.agentSession==m.current?.id && m.clipboard.status==0,"RDP clipboard suspended for agent")
            check(!grant.expired(at:.now) && grant.expired(at:.now + .seconds(301)),"idle expiry")
            grant.idle = .now + .seconds(1200)
            check(grant.expired(at:.now + .seconds(901)),"absolute expiry")
        } else {check(false,"MCP grant")}
        let button=agents.previewStopButton
        check(button?.title=="MCP" && button?.image != nil && button?.action == #selector(AgentBridge.stop),
              "menu bar Stop button")
        check(button?.toolTip?.contains("Studio")==true && button?.toolTip?.contains("Test Agent")==true,
              "menu bar tooltip identifies the session and client")
        menu()
        check(agents.previewStopButton===button && agents.previewStopCommand?.isHidden==false,
              "menu rebuild keeps one active indicator and a fallback command")
        button?.performClick(nil)
        check(agents.grant==nil && agents.previewStopButton==nil && agents.previewStopCommand?.isHidden==true,
              "Stop revokes control and removes both actions")
        check(m.clipboard.agentSession==nil && m.clipboard.enabled,"clipboard preference preserved")
        signal("stopped")
        await waitFor("disconnected")
        for _ in 0..<40 where agents.grant != nil {await delay(0.05)}
        check(agents.grant==nil && agents.previewStopButton==nil,"agent exit revokes control and removes indicator")
        if let port=ProcessInfo.processInfo.environment["WINVELA_TEST_VNC_PORT"] {
            library()
            m.pc=PC(kind:.vnc,name:"Desktop",host:"127.0.0.1",port:port,fit:false,separate:true,udp:false)
            m.save()
            m.password="sample"
            m.save(connect:true)
            for _ in 0..<100 where windows.values.first?.desktop.canvas.texture==nil {await delay(0.05)}
            check(windows.values.first?.desktop.canvas.remoteSize==CGSize(width:960,height:600),"VNC agent fixture")
            agents.share(m.pc,true)
            signal("vnc")
            await waitFor("vncDone")
            for _ in 0..<60 where !windows.isEmpty {await delay(0.05)}
            check(windows.isEmpty,"VNC closed by sample peer")
            if let sshPort=ProcessInfo.processInfo.environment["WINVELA_TEST_SSH_PORT"],
               let key=ProcessInfo.processInfo.environment["WINVELA_TEST_SSH_KEY"] {
                for kind in [DesktopProtocol.ssh,.sftp] {
                    m.pc=PC(kind:kind,name:"Demo "+kind.title,host:"127.0.0.1",port:sshPort,user:"unit",
                            fit:false,separate:true,udp:false,privateKey:key)
                    m.save()
                    check(!m.pc.id.isEmpty,"prepared "+kind.title)
                    agents.share(m.pc,true)
                }
                signal("ssh")
                await waitFor("sshDone")
                if let files=sshPanels.values.compactMap({$0.files}).first {
                    for _ in 0..<60 where files.previewPath==nil {await delay(0.05)}
                    check(files.previewPath=="/folder","release cancels SFTP picker")
                } else {check(false,"missing SFTP browser")}
            }
            if let id=m.sessions.first(where:{$0.kind == .rdp})?.id {showSession(id)}
        }
        if let pin=ProcessInfo.processInfo.environment["WINVELA_RA_PREVIEW_PIN"] {
            let xml="<UPLOADINFO TYPE=\"Escalated\"><UPLOADDATA USERNAME=\"Sample\" LHTICKET=\"\(String(repeating:"0",count:32))\" PassStub=\"e4=3CiFuM6h2qH\" DtStart=\"\(Int(Date().timeIntervalSince1970)-1)\" DtLength=\"60\" RCTICKETENCRYPTED=\"1\" /></UPLOADINFO>"
            let invitation=try! AssistanceInvitation(data:Data(xml.utf8))
            let endpoint=AssistanceInvitation.Endpoint("127.0.0.1",33968,transportSessionID:1440550163)!
            let details=AssistanceInvitation.Details(endpoints:[endpoint],fingerprint:pin,sessionID:"fixture")
            let viewer=try! AssistanceViewer(invitation,details,endpoint,"4X638PTVZTKZ")
            showViewer(viewer)
            for _ in 0..<100 where viewer.image==nil {await delay(0.05)}
            check(viewer.canRequest,"MSRA viewer starts without input")
            agents.share(viewer,true)
            signal("assistance")
            await waitFor("viewOnly")
            viewer.requestControl()
            for _ in 0..<80 where !viewer.controlCurrent {await delay(0.05)}
            check(viewer.controlCurrent,"MSRA peer grants control independently")
            signal("interact")
            await waitFor("interacted")
            viewer.endControl()
            for _ in 0..<80 where !viewer.canRequest {await delay(0.05)}
            signal("revoked")
            await waitFor("msraDone")
            check(agents.grant==nil && viewer.image != nil,"MSRA hand-back invalidates MCP without ending view")
            viewer.close()
        }
        agents.setEnabled(false)
        await delay(0.2)
        signal("disabled")
        await waitFor("done")
        check(m.computers.count>=2 && m.current?.state=="active","stop retains the user's RDP session")
    }
}
#endif
