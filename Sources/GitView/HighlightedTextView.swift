import AppKit
import SwiftUI

struct HighlightedTextView: NSViewRepresentable {
    let document: VersionDocument
    let mode: VersionMode

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = false
        scrollView.borderType = .noBorder

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        textView.textStorage?.setAttributedString(attributedString())
    }

    private func attributedString() -> NSAttributedString {
        let result = NSMutableAttributedString()
        let lines = document.text.components(separatedBy: "\n")
        let gutterWidth = max(3, String(lines.count).count)
        let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)

        for (index, line) in lines.enumerated() {
            let lineNumber = String(format: "%\(gutterWidth)d", index + 1)
            let highlight = index < document.highlights.count ? document.highlights[index] : nil
            let displayLine = "\(lineNumber)  \(line)"
            let attributedLine = NSMutableAttributedString(
                string: displayLine,
                attributes: attributes(for: highlight, font: font)
            )

            attributedLine.addAttributes([
                .foregroundColor: NSColor.secondaryLabelColor
            ], range: NSRange(location: 0, length: gutterWidth))

            result.append(attributedLine)
            if index < lines.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: [.font: font]))
            }
        }

        return result
    }

    private func attributes(for highlight: LineHighlight?, font: NSFont) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ]

        switch highlight {
        case .addition:
            attributes[.backgroundColor] = NSColor.systemGreen.withAlphaComponent(0.16)
            attributes[.foregroundColor] = NSColor.systemGreen.blended(withFraction: 0.28, of: .labelColor) ?? NSColor.systemGreen
        case .deletion:
            attributes[.backgroundColor] = NSColor.systemRed.withAlphaComponent(0.14)
            attributes[.foregroundColor] = NSColor.systemRed.blended(withFraction: 0.25, of: .labelColor) ?? NSColor.systemRed
        case .hunk:
            attributes[.backgroundColor] = NSColor.systemBlue.withAlphaComponent(0.13)
            attributes[.foregroundColor] = NSColor.systemBlue
        case .metadata:
            attributes[.foregroundColor] = NSColor.secondaryLabelColor
        case .changed:
            attributes[.backgroundColor] = NSColor.systemYellow.withAlphaComponent(0.28)
        case nil:
            break
        }

        return attributes
    }
}
