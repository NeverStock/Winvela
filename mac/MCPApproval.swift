import AppKit

// An agent's request can end independently of any document window. Keep it
// out of the sheet queue, especially when moving between full-screen Spaces.
@MainActor
final class AgentApproval: NSPanel {
    let call: AgentCall
    enum Decision { case deny, once, always }
    private var decision: ((Decision) -> Void)?
    let alwaysButton = NSButton(title: L("mcpAlways"), target: nil, action: nil)
    let allowButton = NSButton(title: L("mcpAllow"), target: nil, action: nil)
    let cancelButton = NSButton(title: L("cancel"), target: nil, action: nil)

    init(_ call: AgentCall, title: String, detail: String, action: AgentPermission.Action, decision: @escaping (Decision) -> Void) {
        self.call = call
        self.decision = decision
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        self.title = "Winvela MCP"
        isReleasedWhenClosed = false
        isRestorable = false
        isFloatingPanel = false
        hidesOnDeactivate = false
        level = .normal
        animationBehavior = .none
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let heading = NSTextField(wrappingLabelWithString: title)
        heading.font = .boldSystemFont(ofSize: 15)
        let client = NSTextField(wrappingLabelWithString: call.request.label)
        client.textColor = .secondaryLabelColor
        let message = NSTextField(wrappingLabelWithString: detail)
        let hint = NSTextField(wrappingLabelWithString: "")
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor
        if let verified = call.verifiedClient {
            let key = action == .list ? "mcpAlwaysList" : (action == .assistance ? "mcpAlwaysViewer" : "mcpAlwaysProfile")
            hint.stringValue = L(key, verified.identifier+" ("+verified.team+")")
        } else {
            alwaysButton.isEnabled = false
            hint.stringValue = L("mcpAlwaysUnavailable")
        }
        let buttons = [cancelButton, allowButton, alwaysButton]
        let actions = NSStackView(views: buttons)
        actions.spacing = 10
        actions.distribution = .fillProportionally
        for button in buttons {
            button.controlSize = .large
            button.bezelStyle = .rounded
        }
        cancelButton.target = self
        cancelButton.action = #selector(cancelOperation(_:))
        cancelButton.keyEquivalent = "\u{1b}"
        allowButton.target = self
        allowButton.action = #selector(allow)
        // Return may already be in flight from a remote terminal.
        allowButton.keyEquivalent = ""
        alwaysButton.target = self
        alwaysButton.action = #selector(always)
        alwaysButton.keyEquivalent = ""
        let width = max(394, actions.fittingSize.width.rounded(.up))
        let stack = NSStackView(views: [heading, client, message, hint, actions])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.setCustomSpacing(4, after: heading)
        stack.setCustomSpacing(12, after: message)
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 22, bottom: 20, right: 22)
        for field in [heading, client, message, hint] {
            field.preferredMaxLayoutWidth = width
            field.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        actions.widthAnchor.constraint(equalTo: message.widthAnchor).isActive = true
        setContentSize(stack.fittingSize)
        contentView = stack
        initialFirstResponder = cancelButton
        center()
    }

    @objc private func allow() { resolve(.once) }
    @objc private func always() {
        guard call.verifiedClient != nil else { return }
        resolve(.always)
    }
    override func cancelOperation(_ sender: Any?) { close() }
    override func close() { resolve(.deny) }

    private func resolve(_ choice: Decision) {
        guard let decision else { return }
        self.decision = nil
        orderOut(nil)
        super.close()
        decision(choice)
    }
}
