// Compiled alongside the pinned SwiftTerm sources. Keep access to the live
// cursor and frame driver in this module, without exposing mutable buffers.
import AppKit

public struct TypingPosition {
    public let row, column, columns: Int
    public let cell: CGRect
    public let echoed: String
}

// TerminalView's delegate also receives paste, focus reports and replies to
// terminal queries. Tag only text sent synchronously by a real key press.
@MainActor public final class WinvelaTerminalView: TerminalView {
    public private(set) var typingKey: String?
    public var onEditingBoundary: (() -> Void)?

    public override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .control]).isEmpty
        typingKey = plain && !hasMarkedText() ? event.characters : nil
        defer { typingKey = nil }
        super.keyDown(with: event)
    }

    public override func resignFirstResponder() -> Bool {
        onEditingBoundary?()
        return super.resignFirstResponder()
    }

    public override func mouseDown(with event: NSEvent) {
        onEditingBoundary?()
        super.mouseDown(with: event)
    }

    public override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        onEditingBoundary?()
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }
}

extension TerminalView {
    @MainActor public func requestInteractiveFrame() {
        guard window != nil, !isHiddenOrHasHiddenAncestor,
              frameDriver?.isVisibilitySuspended == false else { return }
        requestImmediateFrame()
    }

    // Use the parser's current position. The last painted caret can still be
    // one frame behind. Copy only cells where we expect a server echo.
    @MainActor public func typingPosition(from start: Int? = nil) -> TypingPosition? {
        guard !terminal.terminalLock.isLockedByCurrentThread, !hasMarkedText() else { return nil }
        return withTerminal { term in
            let b = term.buffer
            guard !term.isDisplayBufferAlternate, !term.synchronizedOutputActive,
                  !term.cursorHidden, !term.currentAttribute.style.contains(.invisible),
                  term.mouseMode == .off, !term.applicationKeypad, !term.bidiRTLPreference,
                  b.yDisp == b.yBase, b.x >= 0, b.x < term.cols,
                  let line = term.getLine(row: b.y), line.renderMode == .single,
                  b.x < line.count else { return nil }
            // Some PTYs fill the unused part of the line with spaces.
            for index in b.x..<line.count {
                let code = line.packedCode(at: index)
                if code != 0 && code != 32 { return nil }
            }
            let first = start ?? b.x
            guard first >= 0, first <= b.x, b.x - first <= 32 else { return nil }
            for index in first..<b.x {
                if line.packedWidth(at: index) != 1 ||
                    line.packedAttribute(at: index).style.contains(.invisible) { return nil }
            }
            let row = b.linesTop + b.yBase + b.y
            let cell = caretRect(screenRow: b.y, absoluteRow: row, visualCol: b.x,
                                 columnWidth: 1, renderMode: .single)
            return TypingPosition(row: row, column: b.x, columns: term.cols, cell: cell,
                                  echoed: line.translateToString(startCol: first, endCol: b.x))
        }
    }
}

extension TerminalView {
    // Read only the painted viewport, never scrollback or locally predicted
    // typing. Concealed cells must remain concealed in the agent's view too.
    @MainActor public func visibleRowsForAgent() -> [String]? {
        guard !terminal.terminalLock.isLockedByCurrentThread else {return nil}
        return withTerminal { term in
            guard !term.synchronizedOutputActive else {return nil}
            var rows = [String]()
            for row in 0..<min(term.rows, 512) {
                guard let line = term.getLine(row: row) else {continue}
                let length = min(line.count, 1024)
                var value = "", start = 0
                for i in 0..<length where line.packedAttribute(at: i).style.contains(.invisible) {
                    if i > start {value += line.translateToString(startCol: start, endCol: i)}
                    value += " "
                    start = i + 1
                }
                if start < length {value += line.translateToString(trimRight: true, startCol: start, endCol: length)}
                rows.append(value)
            }
            return rows
        }
    }
}
