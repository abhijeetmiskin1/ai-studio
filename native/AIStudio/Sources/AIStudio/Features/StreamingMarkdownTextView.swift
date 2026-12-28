import AppKit
import Observation
import SwiftUI

/// Fine-grained @Observable metrics for active token streaming so SwiftUI
/// avoids full-bubble view-tree invalidations on every streamed delta.
@Observable
@MainActor
final class StreamingDisplayMetrics {
    var renderedLength: Int = 0
    var deltaAppends: Int = 0
    var fullResets: Int = 0
}

/// Incremental AppKit NSTextView renderer for active streaming assistant replies.
/// Appends only the newly arrived suffix to `NSTextStorage` instead of re-parsing
/// the entire Markdown AST on every token, keeping streaming smooth at 60/120 Hz.
struct StreamingMarkdownTextView: NSViewRepresentable {
    let text: String
    var fontSize: CGFloat = 14.5
    var metrics: StreamingDisplayMetrics? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> DynamicHeightStreamingTextView {
        let tv = DynamicHeightStreamingTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = true
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.minSize = NSSize(width: 0, height: 18)
        tv.font = NSFont.systemFont(ofSize: fontSize)
        tv.textColor = NSColor.labelColor
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.setContentHuggingPriority(.required, for: .vertical)
        applyDelta(to: tv, coordinator: context.coordinator)
        return tv
    }

    func updateNSView(_ nsView: DynamicHeightStreamingTextView, context: Context) {
        applyDelta(to: nsView, coordinator: context.coordinator)
    }

    private func applyDelta(to textView: DynamicHeightStreamingTextView, coordinator: Coordinator) {
        guard text != coordinator.lastRenderedText else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: coordinator.paragraphStyle,
        ]

        if let storage = textView.textStorage {
            if !coordinator.lastRenderedText.isEmpty, text.hasPrefix(coordinator.lastRenderedText) {
                let delta = String(text.dropFirst(coordinator.lastRenderedText.count))
                if !delta.isEmpty {
                    storage.beginEditing()
                    storage.append(NSAttributedString(string: delta, attributes: attrs))
                    storage.endEditing()
                    metrics?.deltaAppends += 1
                }
            } else {
                storage.beginEditing()
                storage.setAttributedString(NSAttributedString(string: text, attributes: attrs))
                storage.endEditing()
                metrics?.fullResets += 1
            }
        } else {
            textView.string = text
        }

        coordinator.lastRenderedText = text
        metrics?.renderedLength = text.count
        textView.invalidateIntrinsicContentSize()
    }

    final class Coordinator {
        var lastRenderedText: String = ""
        let paragraphStyle: NSParagraphStyle = {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 4.5
            return style
        }()
    }
}

final class DynamicHeightStreamingTextView: NSTextView {
    override var intrinsicContentSize: NSSize {
        guard let container = textContainer, let manager = layoutManager else {
            return super.intrinsicContentSize
        }
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        return NSSize(width: NSView.noIntrinsicMetric, height: max(22, ceil(used.height) + 4))
    }

    override func layout() {
        super.layout()
        invalidateIntrinsicContentSize()
    }
}
