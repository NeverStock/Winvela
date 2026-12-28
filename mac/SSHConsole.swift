import AppKit
import SwiftTerm

/// One terminal and scrollback per SSH session, retained when the session moves
/// between windows. Only the Rust worker owns the SSH channel.
@MainActor
final class SSHConsole: NSView, TerminalViewDelegate {
    static let background = NSColor(srgbRed: 0.065, green: 0.075, blue: 0.095, alpha: 1)
    private let terminal: WinvelaTerminalView
    let typingPreview = SSHTypingPreview(frame: .zero)
    private var onInput: ((Data) -> Bool)?
    private var onResize: ((Int, Int) -> Void)?
    private var grid = (cols: 80, rows: 24)
    private var echoDeadline: ContinuousClock.Instant?

    init(send: @escaping (Data) -> Bool, resize: @escaping (Int, Int) -> Void) {
        onInput = send
        onResize = resize
        var options = TerminalOptions(cols: 80, rows: 24, termName: "xterm-256color", scrollback: 5000)
        // The remote shell must have no access to the Mac's files, shared
        // memory or pasteboard. Explicit user Copy and Paste remain local UI.
        options.maximumOscBytes = 64 * 1024
        options.enableSixelReported = false
        options.inlineImages.maximumDecodedBytes = 0
        options.kittyGraphics.storageLimitBytesPerScreen = 0
        options.kittyGraphics.localMediaPolicy = []
        options.kittyClipboardPolicy = []
        options.enableOsc8Hyperlinks = false
        options.enableRectangularAreaChecksum = false
        terminal = WinvelaTerminalView(frame: .zero,
                                font: .monospacedSystemFont(ofSize: 14, weight: .regular),
                                options: options)
        super.init(frame: .zero)
        wantsLayer = true
        let background = Self.background
        layer?.backgroundColor = background.cgColor
        terminal.nativeBackgroundColor = background
        terminal.nativeForegroundColor = NSColor(white: 0.93, alpha: 1)
        terminal.caretColor = NSColor(white: 0.93, alpha: 1)
        terminal.bellStyle = .none
        terminal.linkReporting = .none
        terminal.copyOnSelect = .off
        terminal.terminalDelegate = self
        terminal.onEditingBoundary = { [weak typingPreview] in typingPreview?.reset() }
        addSubview(terminal)
        addSubview(typingPreview)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        guard bounds.width >= 40, bounds.height >= 40 else { return }
        let frame = bounds.insetBy(dx: 12, dy: 10)
        if terminal.frame != frame { typingPreview.reset(); terminal.frame = frame }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        typingPreview.reset()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        super.viewWillMove(toWindow: newWindow)
        if let newWindow {
            NotificationCenter.default.addObserver(self, selector: #selector(windowInactive),
                name: NSWindow.didResignKeyNotification, object: newWindow)
        }
    }

    @objc private func windowInactive() { typingPreview.reset() }

    #if PREVIEW
    var previewReceived: (() -> Void)?
    var previewTerminal: TerminalView { terminal }
    #endif

    func receive(_ data: Data) {
        guard onInput != nil, !data.isEmpty else { return }
        #if PREVIEW
        previewReceived?()
        #endif
        // SwiftTerm keeps partially received UTF-8 and escape sequences.
        terminal.feed(byteArray: Array(data)[...])
        typingPreview.received(data, in: terminal)
        // Only accelerate the first small reply after input. Shell output and
        // large pastes keep the normal frame cadence.
        if let deadline = echoDeadline {
            echoDeadline = nil
            if data.count <= 4096 && .now <= deadline {
                terminal.requestInteractiveFrame()
            }
        }
    }

    func focus() {
        guard onInput != nil, !isHiddenOrHasHiddenAncestor else { return }
        window?.makeFirstResponder(terminal)
    }

    func agentRows() -> [String]? {
        guard onInput != nil else {return nil}
        return terminal.visibleRowsForAgent()
    }
    func agentWrite(_ data: Data) -> Bool {
        typingPreview.reset()
        return onInput?(data) == true
    }

    var selectedText: String? { terminal.getSelection() }
    func copySelection() {
        if selectedText?.isEmpty == false { terminal.copy(self) }
    }
    func pasteText() {
        if onInput != nil { terminal.paste(self) }
    }
    func selectEverything() { terminal.selectAll(self) }

    func findText() {
        let item = NSMenuItem()
        item.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        terminal.performFindPanelAction(item)
    }

    func finish() {
        typingPreview.reset()
        onInput = nil
        onResize = nil
        terminal.terminalDelegate = nil
        terminal.endProgressReport()
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        guard !data.isEmpty, let onInput else { return }
        guard onInput(Data(data)) else { typingPreview.reset(); return }
        echoDeadline = data.count <= 32 ? .now + .milliseconds(200) : nil
        typingPreview.sent(data, in: terminal)
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        guard newCols > 0, newRows > 0, grid != (newCols, newRows) else { return }
        typingPreview.reset()
        grid = (newCols, newRows)
        onResize?(newCols, newRows)
    }

    // Do not turn untrusted OSC sequences into local actions. The window
    // retains the saved profile title and the clipboard is never read back.
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func clipboardCopy(source: TerminalView, content: Data) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {}
    func scrolled(source: TerminalView, position: Double) {
        if position < 1 { typingPreview.reset() }
    }
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}
