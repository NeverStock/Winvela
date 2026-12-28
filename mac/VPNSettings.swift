import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct VPNProfile: Codable, Identifiable, Equatable {
    let id, name: String
    let awg: Bool
    var openvpn: Bool?
    var kind: String { openvpn == true ? "OpenVPN" : (awg ? "AmneziaWG" : "WireGuard") }
}

struct VPNPicker: View {
    @ObservedObject var model: Model
    @LocalState private var editing = false
    var body: some View {
        let inherited = model.inheritedVPN(model.pc)
        let inheritedName = model.vpns.first { $0.id == inherited }?.name ?? L("error.vpnMissing")
        HStack {
            Picker("VPN", selection: Binding(get: { model.pc.vpn ?? "" }, set: {
                model.pc.vpn = $0.isEmpty ? nil : $0
            })) {
                Text(verbatim: inherited == nil ? L("vpnNone") : "SSH  " + inheritedName).tag("")
                if let id = model.pc.vpn, !model.vpns.contains(where: { $0.id == id }) {
                    Text(L("error.vpnMissing")).tag(id)
                }
                ForEach(model.vpns) { profile in
                    Text(verbatim: profile.name).tag(profile.id)
                        .disabled(inherited != nil && inherited != profile.id)
                }
            }
            Button { editing = true } label: {
                Image(systemName:"ellipsis.circle")
            }.buttonStyle(.borderless).help(L("vpnProfiles")).accessibilityLabel(L("vpnProfiles"))
        }.sheet(isPresented:$editing) {
            VPNManager(model:model,assign:true) { editing = false }
        }
        if let inherited, let id = model.pc.vpn, inherited != id {
            Label(L("error.vpnConflict"),systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
        }
    }
}

struct VPNManager: View {
    @ObservedObject var model: Model
    let assign: Bool
    let close: () -> Void
    @LocalState private var selected: String?
    @LocalState private var file: URL?
    @LocalState private var name = ""
    @LocalState private var stamp = ""
    @LocalState private var login = false
    @LocalState private var user = ""
    @LocalState private var password = ""
    @LocalState private var renaming = false
    @LocalState private var probing = false
    @LocalState private var message = ""
    @LocalState private var failed = false
    @LocalState private var deleting = false
    private var current: VPNProfile? { model.vpns.first { $0.id == selected } }
    private var editing: Bool { file != nil || renaming }

    private func report(_ reply: Reply) -> Bool {
        failed = reply.error != nil
        message = reply.error.map(messageText) ?? ""
        if !failed { model.absorb(reply) }
        return !failed
    }
    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["conf","ovpn"].compactMap { UTType(filenameExtension:$0) }
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url, url.isFileURL else {return}
        let info = model.call(["op":"vpnInspect","path":url.path])
        guard report(info), let stamp = info.vpnStamp else {return}
        self.stamp = stamp
        login = info.vpnLogin == true
        file = url
        name = url.deletingPathExtension().lastPathComponent
        message = ""
    }
    private func save() {
        if let file {
            let reply = model.call(["op":"vpnAdd","path":file.path,"name":name,
                                    "vpnStamp":stamp,"vpnUser":user],pass:password)
            guard report(reply) else {return}
            selected = reply.vpnID
        } else if let selected {
            guard report(model.call(["op":"vpnRename","vpn":selected,"name":name])) else {return}
        }
        finishEditing()
    }
    private func finishEditing() {
        file = nil
        renaming = false
        login = false
        user = ""
        password = ""
        stamp = ""
        message = ""
    }
    private func check(_ id: String) {
        probing = true
        message = ""
        Task { @MainActor in
            // Only the opaque ID crosses this boundary. Never use the shared
            // profile library or UI state from a background thread.
            let error = await Task.detached { unpack(vc_vpn_probe(id)).error }.value
            failed = error != nil
            message = error.map(messageText) ?? L("vpnOK")
            probing = false
        }
    }
    private var profiles: some View {
        List(model.vpns,selection:$selected) { profile in
            HStack(spacing:10) {
                Image(systemName:"lock.shield").font(.title2).foregroundStyle(.secondary)
                VStack(alignment:.leading,spacing:3) {
                    Text(verbatim:profile.name).lineLimit(1).truncationMode(.middle)
                    Text(verbatim:profile.kind).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.vertical,3).tag(profile.id)
        }
        .listStyle(.inset).clipShape(RoundedRectangle(cornerRadius:8))
        .overlay {
            if model.vpns.isEmpty {
                VStack(spacing:8) {
                    Image(systemName:"lock.shield").font(.system(size:34))
                    Text(verbatim:"WireGuard / AmneziaWG / OpenVPN")
                }.foregroundStyle(.secondary)
            }
        }
        .onChange(of:selected) { _,_ in message = "" }
        .disabled(editing || probing)
    }
    @ViewBuilder private var actions: some View {
        if editing {
            if login {
                VStack(alignment:.leading,spacing:12) {
                    Label("OpenVPN",systemImage:"lock.shield").font(.headline)
                    Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:10) {
                        GridRow {
                            Text(L("name"))
                            TextField(L("name"),text:$name).labelsHidden()
                        }
                        GridRow {
                            Text(L("username"))
                            TextField(L("username"),text:$user).labelsHidden()
                        }
                        GridRow {
                            Text(L("password"))
                            SecureField(L("password"),text:$password).labelsHidden()
                        }
                    }.textFieldStyle(.roundedBorder)
                }
                .padding(16).frame(maxWidth:.infinity,alignment:.leading)
                .background(.background,in:RoundedRectangle(cornerRadius:10))
                Spacer(minLength:0)
            }
            HStack {
                if login { Spacer() }
                else { TextField(L("name"),text:$name).textFieldStyle(.roundedBorder) }
                Button(L("cancel")) {finishEditing()}.keyboardShortcut(.cancelAction)
                Button(L("save")) {save()}
                    .disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ||
                              login && (user.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || password.isEmpty))
                    .keyboardShortcut(.defaultAction)
            }
        } else {
            HStack {
                Button {choose()} label: {Label(L("import")+"…",systemImage:"plus")}
                Button {name = current?.name ?? ""; renaming = true; message = ""} label: {
                    Image(systemName:"pencil")
                }.disabled(current == nil).help(L("rename")).accessibilityLabel(L("rename"))
                Button(role:.destructive) {deleting = true} label: {Image(systemName:"trash")}
                    .disabled(current == nil).help(L("delete")).accessibilityLabel(L("delete"))
                Spacer()
                if probing { ProgressView().controlSize(.small) }
                Button(L("vpnTest")) {if let selected {check(selected)}}.disabled(current == nil)
            }.disabled(probing)
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(L("vpnProfiles")).font(.headline)
            Text(L("vpnHint")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !login { profiles }
            actions
            if !message.isEmpty {
                Label(message,systemImage:failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.callout).foregroundStyle(failed ? Color.orange : Color.green)
                    .fixedSize(horizontal:false,vertical:true)
            }
            if !editing {
                Divider()
                HStack {
                    Spacer()
                    Button(L("close"),action:close).keyboardShortcut(.cancelAction)
                    if assign {
                        Button(L("vpnUse")) {model.pc.vpn = selected; close()}
                            .disabled(current == nil || model.inheritedVPN(model.pc).map { $0 != selected } == true)
                            .keyboardShortcut(.defaultAction)
                    }
                }.disabled(probing)
            }
        }.padding(20).frame(width:520,height:420)
        .interactiveDismissDisabled(probing)
        .onDisappear { finishEditing() }
        .onAppear {selected = (assign ? model.pc.vpn ?? model.inheritedVPN(model.pc) : nil) ?? model.vpns.first?.id}
        .alert(L("vpnDelete",current?.name ?? ""),isPresented:$deleting) {
            Button(L("delete"),role:.destructive) {
                if let selected,report(model.call(["op":"vpnRemove","vpn":selected])) {
                    self.selected = model.vpns.first?.id
                }
            }
            Button(L("cancel"),role:.cancel) {}
        }
    }
}
