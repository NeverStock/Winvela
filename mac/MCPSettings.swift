import SwiftUI
import AppKit

extension SettingsWindow {
    func presentAgentSettings(_ app:Application) {
        let sheet=NSWindow(contentRect:NSRect(x:0,y:0,width:510,height:510),
                           styleMask:[.titled],backing:.buffered,defer:false)
        sheet.isReleasedWhenClosed=false
        sheet.title=L("mcpTitle")
        sheet.contentView=NSHostingView(rootView:AgentSettings(bridge:app.agents,model:app.m) { [weak self,weak sheet] in
            if let sheet {self?.endSheet(sheet)}
        })
        beginSheet(sheet)
    }
}

private struct AgentSettings:View {
    @ObservedObject var bridge:AgentBridge
    @ObservedObject var model:Model
    var close:()->Void
    @LocalState private var format=0
    @LocalState private var copied=false
    private var config:String {
        #if PREVIEW
        let binary="/Applications/Winvela.app/Contents/MacOS/Winvela"
        #else
        let binary=Bundle.main.executableURL?.path ?? "/Applications/Winvela.app/Contents/MacOS/Winvela"
        #endif
        let path=String(decoding:(try? JSONEncoder().encode(binary)) ?? Data(),as:UTF8.self)
            .replacingOccurrences(of:"\\/",with:"/")
        if format==0 {return "[mcp_servers.winvela]\ncommand = "+path+"\nargs = [\"--mcp\"]"}
        return "{\"mcpServers\":{\"winvela\":{\n  \"command\": "+path+",\n  \"args\": [\"--mcp\"]\n}}}"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(systemName:"network").font(.title2).foregroundStyle(Color.accentColor)
                Text("Winvela MCP").font(.headline)
                Spacer()
                Toggle("MCP",isOn:Binding(get:{bridge.enabled},set:{bridge.setEnabled($0)}))
                    .labelsHidden().toggleStyle(.switch)
            }
            Text(L(bridge.failed ? "mcpFailed":"mcpHint")).font(.callout)
                .foregroundStyle(bridge.failed ? Color.orange:.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Text(L("connections")).fontWeight(.medium)
                Spacer()
                if bridge.grant != nil {Button(L("mcpStop"),role:.destructive){bridge.stop()}}
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    if model.computers.isEmpty && bridge.app.viewers.isEmpty {
                        Text(L("noConnections")).foregroundStyle(.secondary).padding(10)
                    }
                    ForEach(model.computers) {pc in
                        Toggle(isOn:Binding(get:{bridge.includes(pc)},set:{bridge.share(pc,$0)})) {
                            HStack {
                                Text(pc.title).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(pc.kind.title).foregroundStyle(.secondary).font(.callout.monospaced())
                            }
                        }.help(pc.address).padding(.horizontal,10).frame(height:30)
                    }
                    ForEach(Array(bridge.app.viewers.keys),id:\.self) {id in
                        if let viewer=bridge.app.viewers[id],!viewer.finished {
                            Toggle(L("raTitle")+"   "+viewer.address,
                                isOn:Binding(get:{bridge.temporary.contains(id)},set:{bridge.share(viewer,$0)}))
                                .padding(.horizontal,10).frame(height:30)
                        }
                    }
                }.padding(.vertical,4)
            }.background(.background,in:RoundedRectangle(cornerRadius:8))
             .overlay(RoundedRectangle(cornerRadius:8).stroke(.quaternary)).disabled(!bridge.enabled)
            HStack {
                Picker("MCP",selection:$format){
                    Text("Codex").tag(0)
                    Text("JSON").tag(1)
                }.labelsHidden().pickerStyle(.segmented).frame(width:180)
                Spacer()
                Button {
                    model.clipboard.board.clearContents()
                    copied=model.clipboard.board.setString(config,forType:.string)
                    DispatchQueue.main.asyncAfter(deadline:.now()+1.5){copied=false}
                } label:{Label(L("copy"),systemImage:copied ? "checkmark":"doc.on.doc")}
            }
            Text(verbatim:config).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                .frame(maxWidth:.infinity,alignment:.leading).padding(10)
                .background(.quaternary,in:RoundedRectangle(cornerRadius:8))
            HStack {
                Button(L("mcpReset"),role:.destructive){bridge.resetPermissions()}
                    .disabled(bridge.remembered.isEmpty)
                Spacer()
                Button(L("close"),action:close).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:510,height:510)
    }
}
