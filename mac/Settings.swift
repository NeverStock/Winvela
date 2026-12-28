import SwiftUI
import AppKit

// One non-modal settings window shared by the library and every desktop.
@MainActor
final class SettingsWindow: NSWindow {
    private unowned let app: Application
    private(set) weak var source: NSWindow?
    private var sessionID: UInt64?
    private var lastDenied = false
    let language = NSPopUpButton(frame: .zero, pullsDown: false)
    let sharing = NSSwitch()
    private let vpnLabel = NSTextField(labelWithString: "")
    private let vpnButton = NSButton(title: "VPN…",target:nil,action:nil)
    private let agentLabel = NSTextField(labelWithString: "")
    private let agentButton = NSButton(title: "MCP…", target: nil, action: nil)
    let updateSwitch = NSSwitch()
    private let updateLabel = NSTextField(labelWithString: "")
    private let updateHint = NSTextField(wrappingLabelWithString: "")
    let channel = NSTextField(labelWithString: "")
    private let languageLabel = NSTextField(labelWithString: "")
    private let shareLabel = NSTextField(labelWithString: "")
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let rows = NSStackView()
    private let contentWidth: CGFloat = 476

    init(app: Application) {
        self.app = app
        super.init(contentRect: NSRect(x: 0, y: 0, width: contentWidth, height: 190),
                   styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isRestorable = false
        tabbingMode = .disallowed
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        delegate = app
        language.target = self
        language.action = #selector(chooseLanguage)
        language.widthAnchor.constraint(equalToConstant: 204).isActive = true
        sharing.target = self
        sharing.action = #selector(changeSharing)
        updateSwitch.target = self
        updateSwitch.action = #selector(changeUpdates)
        for text in [hint,channel,updateHint] {
            text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            text.textColor = .secondaryLabelColor
        }
        hint.preferredMaxLayoutWidth = 320
        updateHint.preferredMaxLayoutWidth = 320
        updateHint.setContentCompressionResistancePriority(.required, for: .vertical)
        hint.setContentCompressionResistancePriority(.required, for: .vertical)
        channel.lineBreakMode = .byTruncatingMiddle
        channel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 12
        rows.translatesAutoresizingMaskIntoConstraints = false
        contentView!.addSubview(rows)
        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: contentView!.leadingAnchor, constant: 20),
            rows.topAnchor.constraint(equalTo: contentView!.topAnchor, constant: 18),
            rows.widthAnchor.constraint(equalToConstant: contentWidth - 40)
        ])
        addRow("globe", labels: [languageLabel], control: language)
        addRow("doc.on.clipboard", labels: [shareLabel,hint,channel], control: sharing)
        addRow("arrow.triangle.2.circlepath", labels: [updateLabel,updateHint], control: updateSwitch)
        vpnButton.target = self
        vpnButton.action = #selector(vpnSettings)
        vpnButton.bezelStyle = .rounded
        addRow("lock.shield", labels:[vpnLabel], control:vpnButton)
        agentButton.target = self
        agentButton.action = #selector(agentSettings)
        agentButton.bezelStyle = .rounded
        addRow("network", labels: [agentLabel], control: agentButton)
        localize()
        center()
    }

    private func addRow(_ symbol: String, labels: [NSTextField], control: NSControl) {
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        icon.contentTintColor = .controlAccentColor
        icon.setAccessibilityElement(false)
        let text = NSStackView(views: labels)
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 4
        let box = NSBox()
        box.titlePosition = .noTitle
        box.contentViewMargins = .zero
        rows.addArrangedSubview(box)
        let body = box.contentView!
        for view in [icon, text, control] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(view)
        }
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            box.widthAnchor.constraint(equalTo: rows.widthAnchor),
            icon.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 14),
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.centerYAnchor.constraint(equalTo: body.centerYAnchor),
            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 11),
            text.trailingAnchor.constraint(equalTo: control.leadingAnchor, constant: -12),
            text.topAnchor.constraint(equalTo: body.topAnchor, constant: 15),
            text.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -15),
            control.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -14),
            control.centerYAnchor.constraint(equalTo: body.centerYAnchor)
        ])
        for field in labels.dropFirst() {
            field.widthAnchor.constraint(equalTo: text.widthAnchor).isActive = true
        }
    }

    func localize() {
        title = L("settings")
        vpnLabel.stringValue=L("vpnProfiles")
        vpnButton.setAccessibilityLabel(L("vpnProfiles"))
        agentLabel.stringValue=L("mcpTitle")
        agentButton.setAccessibilityLabel(L("mcpTitle")+" MCP")
        languageLabel.stringValue = L("language")
        language.setAccessibilityLabel(languageLabel.stringValue)
        language.removeAllItems()
        for (tag, name) in [("auto", L("automatic"))] + Language.supported {
            language.addItem(withTitle: name)
            let item = language.lastItem!
            item.representedObject = tag
            if tag == Language.shared.selection { language.select(item) }
            if tag == "auto" { language.menu?.addItem(.separator()) }
        }
        shareLabel.stringValue = L("clipboard")
        sharing.setAccessibilityLabel(shareLabel.stringValue)
        hint.stringValue = L("clipboardHint")
        sharing.setAccessibilityHelp(hint.stringValue)
        updateSwitch.state = app.updates.automatic ? .on : .off
        updateLabel.stringValue = L("updateAuto")
        updateHint.stringValue = L("updateHint")
        updateSwitch.setAccessibilityLabel(updateLabel.stringValue)
        updateSwitch.setAccessibilityHelp(updateHint.stringValue)
        refresh(force: true)
    }

    func follow(_ window: NSWindow, canvas: Canvas?) {
        guard window !== self else { return }
        source = window
        sessionID = canvas?.id
        lastDenied = canvas?.clipboard.status == -1
        refresh()
    }

    func refresh(force: Bool = false) {
        let clip = app.m.clipboard
        if (sharing.state == .on) != clip.enabled { sharing.state = clip.enabled ? .on : .off }
        var status = ""
        if let id = sessionID, let session = app.m.session(id), session.state == "active" {
            // Query the channel without claiming keyboard focus or clipboard ownership.
            let message: String
            if clip.enabled {
                let state = vc_clipboard_status(app.m.core, id)
                if app.inputCanvas?.id == id { lastDenied = state == -1 }
                switch state {
                case 0: message = L("channelMissing")
                case -1: message = L("channelDenied")
                case 2: message = L("waiting")
                default: message = L(lastDenied ? "channelDenied" : "clipAvailable")
                }
            } else {
                message = L("clipOff")
            }
            status = session.name + " — " + message
        }
        guard force || status != channel.stringValue else { return }
        channel.stringValue = status
        channel.toolTip = status.isEmpty ? nil : status
        channel.isHidden = status.isEmpty
        rows.layoutSubtreeIfNeeded()
        let height = ceil(rows.fittingSize.height) + 38
        if contentView?.bounds.height != height {
            let top = frame.maxY
            setContentSize(NSSize(width: contentWidth, height: height))
            setFrameTopLeftPoint(NSPoint(x: frame.minX, y: top))
        }
    }

    @objc func vpnSettings(){
        guard attachedSheet==nil else{return}
        let sheet=NSWindow(contentRect:NSRect(x:0,y:0,width:520,height:420),
                           styleMask:[.titled],backing:.buffered,defer:false)
        sheet.isReleasedWhenClosed=false
        sheet.title=L("vpnProfiles")
        sheet.contentView=NSHostingView(rootView:VPNManager(model:app.m,assign:false) { [weak self,weak sheet] in
            if let sheet {self?.endSheet(sheet)}
        })
        beginSheet(sheet)
    }
    @objc func agentSettings() {
        guard attachedSheet==nil else {return}
        presentAgentSettings(app)
    }
    @objc private func chooseLanguage() {
        guard let tag = language.selectedItem?.representedObject as? String else { return }
        app.applyLanguage(tag)
    }
    @objc private func changeSharing() {
        app.m.clipboard.enabled = sharing.state == .on
        if let canvas = app.inputCanvas { app.m.clipboard.sync(canvas, force: true) }
        lastDenied = false
        refresh()
    }
    @objc private func changeUpdates() {
        app.updates.automatic = updateSwitch.state == .on
    }
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

extension Application {
    @objc func showSettings() {
        let dialog = settingsWindow ?? SettingsWindow(app: self)
        settingsWindow = dialog
        if let source = inputWindow ?? NSApp.keyWindow, source !== dialog {
            dialog.follow(source, canvas: inputCanvas)
        }
        front(dialog)
    }
}
