import AppKit

// Keep installation controls outside the scroll view, even for a long changelog.
@MainActor
final class UpdateNotesView: NSView {
    let title = NSTextField(labelWithString: L("updateNotes"))
    let scroll = NSScrollView()
    // A focused text view is centered by NSAlert, hiding the first changes.
    // Keep it selectable by mouse, with keyboard focus on the dialog controls.
    private final class NotesText: NSTextView {
        override var canBecomeKeyView: Bool { false }
    }
    let text: NSTextView = NotesText()

    init(_ notes: [WinvelaRelease.Note]) {
        let width: CGFloat = 408
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 200))
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.sizeToFit()
        addSubview(title)

        scroll.frame = NSRect(x: 0, y: 0, width: width, height: 1)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 9
        scroll.layer?.masksToBounds = true
        addSubview(scroll)

        text.isEditable = false
        text.isSelectable = true
        text.isAutomaticLinkDetectionEnabled = false
        text.setAccessibilityLabel(title.stringValue)
        text.backgroundColor = .textBackgroundColor
        text.textContainerInset = NSSize(width: 12, height: 10)
        text.textContainer?.lineFragmentPadding = 0
        text.isHorizontallyResizable = false
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.setFrameSize(scroll.contentSize)
        text.textStorage?.setAttributedString(Self.content(notes))
        text.setSelectedRange(NSRange(location: 0, length: 0))
        // Measure the wrapped text before NSScrollView imposes its minimum height.
        let layout = text.layoutManager!
        let container = text.textContainer!
        layout.ensureLayout(for: container)
        let contentHeight = ceil(layout.usedRect(for: container).height + 2 * text.textContainerInset.height)
        let height = min(180, contentHeight)
        scroll.setFrameSize(NSSize(width: width, height: height))
        text.setFrameSize(NSSize(width: scroll.contentSize.width, height: contentHeight))
        scroll.documentView = text
        title.setFrameOrigin(NSPoint(x: 2, y: height + 7))
        setFrameSize(NSSize(width: width, height: title.frame.maxY))
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func content(_ notes: [WinvelaRelease.Note]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, note) in notes.enumerated() {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 2
            paragraph.paragraphSpacing = 8
            if note.isItem { paragraph.headIndent = 16 }
            func append(_ value: String, font: NSFont, color: NSColor = .labelColor) {
                result.append(NSAttributedString(string: value, attributes: [
                    .font: font, .foregroundColor: color, .paragraphStyle: paragraph
                ]))
            }
            if note.isItem { append("–  ", font: .systemFont(ofSize: 13), color: .secondaryLabelColor) }
            for span in note.spans {
                let font: NSFont = span.code ? .monospacedSystemFont(ofSize: 12, weight: .regular)
                    : .systemFont(ofSize: 13, weight: note.isHeading || span.bold ? .semibold : .regular)
                append(span.text, font: font)
            }
            if index < notes.count - 1 { append("\n", font: .systemFont(ofSize: 13)) }
        }
        return result
    }
}
