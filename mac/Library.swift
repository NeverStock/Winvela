import SwiftUI
import AppKit
import UniformTypeIdentifiers

typealias LocalState<T> = SwiftUI.State<T>

struct SearchBox: NSViewRepresentable {
    @Binding var value:String
    let placeholder:String
    class Coordinator:NSObject,NSSearchFieldDelegate {
        var input:SearchBox
        init(_ input:SearchBox){self.input=input}
        func controlTextDidChange(_ notification:Notification){
            if let box=notification.object as? NSSearchField {input.value=box.stringValue}
        }
    }
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeNSView(context:Context)->NSSearchField{
        let search=NSSearchField()
        search.placeholderString=placeholder
        search.delegate=context.coordinator
        search.sendsSearchStringImmediately=true
        search.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return search
    }
    func updateNSView(_ search:NSSearchField,context:Context){
        search.placeholderString=placeholder
        if search.stringValue != value {search.stringValue=value}
    }
}

struct Sources:View {
    @ObservedObject var m:Model
    @LocalState var collapsed=Set<String>()
    var filtered:[PC] { m.computers.filter{pc in
        m.search.isEmpty || [pc.name,pc.address,pc.folder,pc.user,pc.kind.title].contains{$0.localizedCaseInsensitiveContains(m.search)}
    }}
    var selection:Binding<String?> {
        Binding(get:{filtered.contains(where:{$0.id==m.pc.id}) ? m.pc.id : nil},set:{value in
            if let value,let pc=m.computers.first(where:{$0.id==value}),pc.id != m.pc.id {
                DispatchQueue.main.async {m.select(pc)}
            }
        })
    }
    func group(_ name:String)->some View {
        let rows=filtered.filter{$0.folder==name}.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending}
        return Section(isExpanded:Binding(get:{!collapsed.contains(name) || !m.search.isEmpty},set:{open in
            if open {collapsed.remove(name)}else{collapsed.insert(name)}
        })){
            ForEach(rows) {pc in
                HStack(spacing:10){
                    Image(systemName:pc.kind.icon).font(.system(size:18)).frame(width:24).foregroundStyle(.secondary)
                    VStack(alignment:.leading,spacing:3){
                        Text(pc.name).lineLimit(1)
                        Text(verbatim:pc.kind.title+(pc.vpn != nil || m.inheritedVPN(pc) != nil ? "  VPN   " : "   ")+pc.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(.vertical,5).frame(maxWidth:.infinity,alignment:.leading)
                .contentShape(Rectangle()).tag(pc.id)
                .simultaneousGesture(TapGesture(count:2).onEnded{
                    if pc.id==m.pc.id {m.save(connect:true)}
                })
                .contextMenu{
                    Button(L("connect")){m.select(pc);if m.pc.id==pc.id {m.save(connect:true)}}
                    Button(L("editPC")){m.select(pc)}
                    if let fp=m.pins[pc.id] {
                        Button(pc.kind.forgetTitle+"…"){m.forgetCertificate(pc,fingerprint:fp)}
                    }
                    Divider()
                    Button(L("delete")+"…",role:.destructive){m.select(pc);if m.pc.id==pc.id {m.remove()}}
                }
            }
        } header:{
            HStack(spacing:5){
                if !name.isEmpty {Image(systemName:"folder.fill").foregroundStyle(Color.accentColor)}
                Text(name.isEmpty ? (m.folders.isEmpty ? L("computers") : L("ungrouped")) : name)
                Spacer()
                if !name.isEmpty {
                    Menu{
                        Button(L("rename")+"…"){m.folder(name)}
                        Button(L("deleteFolder")+"…",role:.destructive){m.folder(name,remove:true)}
                    }label:{ Image(systemName:"ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(L("folderActions"))
                }
            }.textCase(nil)
        }
    }
    var body:some View {
        VStack(spacing:0){
            SearchBox(value:$m.search,placeholder:L("search")).frame(height:28).padding(.horizontal,12).padding(.vertical,8)
            List(selection:selection){
                ForEach((m.names+[""]).filter{ name in
                    filtered.contains(where:{$0.folder==name}) || (m.search.isEmpty && !name.isEmpty)
                },id:\.self){name in group(name)}
            }
            .listStyle(.sidebar)
            .id(m.search.isEmpty)
            .overlay{
                if filtered.isEmpty && !m.search.isEmpty {
                    ContentUnavailableView(L("noResults"),systemImage:"magnifyingglass")
                }else if m.computers.isEmpty && m.folders.isEmpty {
                    VStack(spacing:12){
                        Image(systemName:"desktopcomputer").font(.system(size:30)).foregroundStyle(.secondary)
                        Text(L("noConnections")).font(.headline)
                        Button(L("import")+"…"){m.app?.files()}
                    }
                }
            }
            Divider().padding(.horizontal,12)
            HStack(spacing:12){
                Menu{
                    Button(L("newPC")){m.select(PC())}
                    Button(L("newFolder")+"…"){m.folder()}
                }label:{Image(systemName:"plus")}
                .menuStyle(.borderlessButton).fixedSize().help(L("add"))
                Spacer()
                if m.importing {ProgressView().controlSize(.small)}
                Menu(L("import")){
                    Button(L("fromWindows")){m.load(nil)}
                    Button(L("fromRDP")+"…"){m.app?.files()}
                }.menuStyle(.borderlessButton).fixedSize().disabled(m.importing)
            }.padding(.horizontal,17).padding(.vertical,12)
        }
        .onChange(of:m.pc.folder){_,name in collapsed.remove(name)}
    }
}

struct ImportView:View {
    @ObservedObject var m:Model
    let review:ImportList
    @LocalState var omit=Set<String>()
    @LocalState var folder:String
    init(m:Model,review:ImportList){
        self.m=m
        self.review=review
        _folder=State(initialValue:review.folder)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            Text(L("importTitle")).font(.title2.bold())
            Text(L("chooseImport")).foregroundStyle(.secondary)
            List(review.items){pc in
                Toggle(isOn:Binding(get:{!omit.contains(pc.id)},set:{on in
                    if on {omit.remove(pc.id)}else{omit.insert(pc.id)}
                })){
                    VStack(alignment:.leading){
                        Text(pc.name)
                        Text([pc.address,pc.user].filter{!$0.isEmpty}.joined(separator:"    ")).foregroundStyle(.secondary).font(.caption)
                    }.padding(.vertical,3)
                }.toggleStyle(.checkbox)
            }.border(.separator)
            TextField(L("folder"),text:$folder,prompt:Text(L("ungrouped"))).textFieldStyle(.roundedBorder)
            HStack{
                Text(verbatim:"\(L("skipped")) \(review.skipped)    \(L("duplicates")) \(review.duplicates)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L("cancel")){m.review=nil}.keyboardShortcut(.cancelAction)
                Button(L("import")){m.finishImport(review.items.filter{!omit.contains($0.id)},folder)}
                  .disabled(omit.count==review.items.count).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:520,height:436)
    }
}

struct Editor:View {
    @ObservedObject var m:Model
    @FocusState var field:String?
    let sizes=[[1024,768],[1280,800],[1440,900],[1512,982],[1600,900],[1920,1080],[2560,1440],[3840,2160]]
    var sizeChoices:[[Int]] {sizes.contains(m.pc.size) ? sizes : sizes+[m.pc.size]}
    var size:Binding<[Int]> {
        Binding(get:{m.pc.fit ? []:m.pc.size},set:{value in m.pc.fit=value.isEmpty;if !value.isEmpty {m.pc.size=value}})
    }
    private var vncRoute:some View {
        let profiles=m.computers.filter{$0.kind == .ssh}
        let selected=profiles.first{$0.id == m.pc.sshTunnel}
        let valid=selected.map{($0.remember || $0.privateKey != nil) && !$0.user.isEmpty &&
            $0.host.lowercased()==m.pc.host.lowercased()} ?? false
        let direct=m.pc.sshTunnel==nil
        let hint=direct ? "vncHint" : !valid ? "error.vncTunnelProfile" :
            m.pins[m.pc.sshTunnel ?? ""]==nil ? "error.vncTunnelKey" : "vncTunnelHint"
        return Group {
            Picker(L("vncTunnel"),selection:Binding(get:{m.pc.sshTunnel ?? ""},set:{ id in
                m.pc.sshTunnel=id.isEmpty ? nil:id
                if let profile=profiles.first(where:{$0.id==id}) {m.pc.host=profile.host}
            })){
                Text(L("vncDirect")).tag("")
                if let id=m.pc.sshTunnel,selected==nil {Text(L("error.profile")).tag(id)}
                ForEach(profiles){ profile in
                    Text(verbatim:profile.title+"  ("+profile.address+")").tag(profile.id)
                }
            }
            Label(L(hint),systemImage:direct ? "lock.open":hint=="vncTunnelHint" ? "lock.fill":"exclamationmark.triangle")
                .font(.callout).foregroundStyle(hint.hasPrefix("error.") ? Color.orange : Color.secondary)
                .fixedSize(horizontal:false,vertical:true)
        }
    }
    @ViewBuilder var credentials:some View {
        if m.pc.kind.usesSSH {
            Picker(L("sshAuthMethod"),selection:Binding(get:{m.pc.privateKey != nil},set:m.selectKeyLogin)) {
                Text(L("password")).tag(false)
                Text(L("sshPrivateKey")).tag(true)
            }
        }
        if let path=m.pc.privateKey, m.pc.kind.usesSSH {
            LabeledContent(L("sshPrivateKey")){
                if !path.isEmpty {
                    Label(URL(fileURLWithPath:path).lastPathComponent,systemImage:"key")
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(path)
                }
                Button(L("sshChooseKey"),action:m.choosePrivateKey)
            }
            SecureField(L("sshPassphrase"),text:$m.passphrase,prompt:Text(L("sshOptional")))
                .focused($field,equals:"passphrase").onSubmit{m.save(connect:true)}
        } else {
            SecureField(L("password"),text:$m.password,prompt:Text(m.hasPassword ? L("stored"):m.pc.kind.passwordHint))
                .focused($field,equals:"password").onSubmit{m.save(connect:true)}
            Toggle(L("remember"),isOn:$m.pc.remember).toggleStyle(.switch)
        }
    }
    var details:some View {
        Form{
            Section{
                if m.pc.id.isEmpty {
                    Picker(L("protocol"),selection:Binding(get:{m.pc.kind},set:m.selectProtocol)){
                        ForEach(DesktopProtocol.allCases,id:\.self){kind in Text(verbatim:kind.title).tag(kind)}
                    }.pickerStyle(.segmented)
                }
                TextField(L("name"),text:$m.pc.name,prompt:Text(L("nameHint"))).focused($field,equals:"name")
                TextField(L("computer"),text:$m.pc.host,prompt:Text(L("hostHint"))).focused($field,equals:"host")
                    .disabled(m.pc.sshTunnel != nil)
                TextField(L("port"),text:$m.pc.port,prompt:Text(m.pc.kind.defaultPort))
                VPNPicker(model:m)
                Picker(L("folder"),selection:$m.pc.folder){
                    Text(L("ungrouped")).tag("")
                    ForEach(m.names,id:\.self){ name in Text(name).tag(name)}
                }
            }
            Section(L("account")){
                if m.pc.kind != .vnc {
                    TextField(L("username"),text:$m.pc.user,prompt:Text(L(m.pc.kind.usesSSH ? "sshUser":"loginHint"))).focused($field,equals:"user")
                } else {
                    vncRoute
                }
                credentials
            }
            if m.pc.kind == .rdp {
                Section(L("audio")){
                    Toggle(isOn:$m.pc.audio.playback){
                        Label(L("playback"),systemImage:"speaker.wave.2")
                    }.toggleStyle(.switch)
                    Toggle(isOn:$m.pc.audio.microphone){
                        Label(L("microphone"),systemImage:"mic")
                    }.toggleStyle(.switch)
                    Toggle(isOn:$m.pc.audio.live){
                        Label(L("liveAudio"),systemImage:"slider.horizontal.3")
                    }.toggleStyle(.switch).help(L("liveCost"))
                    if m.pc.audio.live {
                        Text(L("liveCost")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
            Section(L("display")){
                Toggle(L("separate"),isOn:$m.pc.separate).toggleStyle(.switch)
                    .help(L("rememberFrame"))
                if m.pc.kind == .rdp {
                    Picker(selection:size){
                        Text(L("fit")).tag([Int]())
                        Divider()
                        ForEach(sizeChoices,id:\.self){v in Text(verbatim:"\(v[0]) × \(v[1])").tag(v)}
                    }label:{Text(L("resolution"))}
                    Picker(L("scale"),selection:$m.pc.scale){
                        ForEach([100,125,150,175,200,250,300,400,500],id:\.self){v in Text(verbatim:"\(v)% (\(v*96/100) DPI)").tag(v)}
                    }
                    Picker(L("transport"),selection:$m.pc.udp){
                        Text(L("autoTransport")).tag(true)
                        Text(L("tcpOnly")).tag(false)
                    }
                }
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
    }
    var body:some View{
        VStack(spacing:0){
            HStack(spacing:16){
                Image(systemName:m.pc.kind.icon).font(.system(size:39,weight:.medium)).foregroundStyle(Color.accentColor.gradient)
                VStack(alignment:.leading,spacing:4){
                    Text(m.pc.title).font(.title2.weight(.semibold)).lineLimit(1)
                    Text(verbatim:m.pc.host.isEmpty ? (m.pc.kind == .rdp ? L("direct"):m.pc.kind.title) : m.pc.kind.title+"   "+m.pc.address)
                        .foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                }
                Spacer()
                if m.dirty {Text(L("modified")).font(.callout).foregroundStyle(.secondary)}
            }.padding(.horizontal,34).padding(.top,18).padding(.bottom,3)
            details
            if !m.notice.isEmpty {
                Label(m.notice,systemImage:m.isError ? "exclamationmark.triangle.fill" : "checkmark.circle")
                    .foregroundStyle(m.isError ? Color.orange : Color.secondary)
                    .font(.callout).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,22).padding(.bottom,9)
            }
            Divider()
            HStack(spacing:10){
                if m.saved != nil {Button(role:.destructive,action:{m.remove()}){Image(systemName:"trash")}.help(L("deletePC")+"…")}
                Spacer()
                Button(L("save")){m.save()}.disabled(!m.dirty && m.saved != nil).keyboardShortcut("s")
                let alternative=L(m.pc.separate ? "mainOnce":"separateOnce")
                Button(action:{m.save(connect:true,separate:!m.pc.separate)}){
                    Image(systemName:m.pc.separate ? "arrow.down.backward.square":"arrow.up.forward.square")
                }.help(alternative).accessibilityLabel(alternative)
                Button(L("connect")){m.save(connect:true)}.keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }.disabled(m.askingForMic).controlSize(.large).padding(.horizontal,20).padding(.vertical,14)
        }
        .background(Color(nsColor:.windowBackgroundColor))
        .onChange(of:m.focus){_,next in if !next.isEmpty {field=next;m.focus=""}}
        .sheet(item:$m.invitation){item in InvitationView(invitation:item,open:{viewer in
            m.app?.showViewer(viewer)
        }){m.invitation=nil}}
        .sheet(item:$m.review){review in ImportView(m:m,review:review)}
        .onDrop(of:[UTType.fileURL],isTargeted:nil){providers in
            Task{@MainActor in
                var paths=[String]()
                for provider in providers{
                    if let data=try? await provider.loadItem(forTypeIdentifier:UTType.fileURL.identifier) as? Data,
                       let url=URL(dataRepresentation:data,relativeTo:nil),url.isFileURL {paths.append(url.path)}
                }
                let invitations=paths.map{URL(fileURLWithPath:$0)}.filter{$0.pathExtension.lowercased()=="msrcincident"}
                if invitations.isEmpty {
                    if !paths.isEmpty {m.load(paths)}
                } else if paths.count==1,let url=invitations.first {
                    m.app?.reviewInvitation(url)
                } else {
                    m.tell("error.raFile",true)
                }
            }
            return true
        }
    }
}
