import AppKit
import SwiftTerm

/// A short-lived, non-selectable view over blank cells. The SSH stream is
/// always fed to SwiftTerm unmodified, including mismatches and escape codes.
@MainActor
final class SSHTypingPreview: NSView {
    var enabled = true { didSet { reset() } }
    private var anchor: TypingPosition?
    private var confirmed = false
    private var pending = [Character]()
    private var expiry: DispatchWorkItem?
    private var font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
    private var cellWidth: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func reset() {
        expiry?.cancel()
        expiry = nil
        anchor = nil
        confirmed = false
        pending.removeAll()
        isHidden = true
    }

    // Use only single-cell committed text. IME preedit, paste, wide glyphs,
    // editing commands and navigation stay entirely under PTY control.
    func sent(_ data: ArraySlice<UInt8>, in terminal: WinvelaTerminalView) {
        guard enabled, let key = terminal.typingKey, key.utf8.elementsEqual(data),
              key.unicodeScalars.count == 1, let scalar = key.unicodeScalars.first,
              (0x20...0x7e).contains(scalar.value) || (0xa1...0x24f).contains(scalar.value)
                  || (0x370...0x58f).contains(scalar.value),
              !CharacterSet.nonBaseCharacters.contains(scalar),
              !CharacterSet.controlCharacters.contains(scalar),
              let position = terminal.typingPosition(),
              pending.count < 32, position.column + pending.count + 1 < position.columns
        else { reset(); return }
        if anchor?.row != position.row || anchor?.column != position.column { reset() }
        anchor = position
        if !confirmed {
            // A masked password prompt may echo a star for every key. Keep
            // a short burst hidden until the server echoes the first key.
            if pending.isEmpty {
                guard key != "*", key != " " else { reset(); return }
            } else {
                // Do not extend the initial deadline on additional input.
                guard pending.count < 8 else { reset(); return }
                pending.append(Character(key))
                return
            }
        }
        pending.append(Character(key))
        update(in: terminal)
    }

    func received(_ data: Data, in terminal: WinvelaTerminalView) {
        guard let old = anchor else { return }
        guard !pending.isEmpty, data.count <= 4096, !data.contains(10),
              let next = terminal.typingPosition(from: old.column), next.row == old.row
        else { reset(); return }
        let count = next.column - old.column
        // A fragment of a UTF-8 character or an ANSI prefix need not move
        // the cursor at all. Never extend the deadline on a partial reply.
        if count == 0 {
            if data.contains(13) || data.contains(8) { reset() }
            return
        }
        guard count > 0, count <= pending.count,
              next.echoed == String(pending.prefix(count)) else { reset(); return }
        pending.removeFirst(count)
        confirmed = true
        anchor = next
        update(in: terminal)
    }

    private func update(in terminal: TerminalView) {
        expiry?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.reset() }
        expiry = task
        DispatchQueue.main.asyncAfter(deadline: .now() + (pending.isEmpty ? 10 : 0.4), execute: task)
        guard confirmed, !pending.isEmpty, let anchor else { isHidden = true; return }
        let cell = terminal.convert(anchor.cell, to: superview)
        cellWidth = cell.width
        font = terminal.font
        frame = NSRect(x: cell.minX, y: cell.minY,
                       width: cellWidth * CGFloat(pending.count) + 2, height: cell.height)
        isHidden = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !isHidden else { return }
        SSHConsole.background.setFill()
        bounds.fill()
        let ink = NSColor(white: 0.93, alpha: 1)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink, .kern: 0]
        let y = (bounds.height - (font.ascender - font.descender)) / 2
        for (index, character) in pending.enumerated() {
            (String(character) as NSString).draw(at: NSPoint(x: CGFloat(index)*cellWidth, y: y),
                                                 withAttributes: attrs)
        }
        ink.setFill()
        NSRect(x: bounds.maxX - 2, y: 1, width: 1.5, height: bounds.height - 2).fill()
    }

    #if PREVIEW
    var visibleText: String { isHidden ? "" : String(pending) }
    #endif
}
