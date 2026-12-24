import AppKit

@MainActor
final class Overlay {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private let label = NSTextField(wrappingLabelWithString: "")
    private var timeout: Task<Void, Never>?
    var atTop = false
    var large = false

    init() {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        let background = NSView()
        background.wantsLayer = true
        background.layer?.cornerRadius = 15
        background.layer?.cornerCurve = .continuous
        background.layer?.backgroundColor = NSColor(srgbRed: 0.035, green: 0.045, blue: 0.065, alpha: 0.91).cgColor
        background.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        background.layer?.borderWidth = 1
        label.textColor = .white
        label.alignment = .center
        label.maximumNumberOfLines = 2
        background.addSubview(label)
        panel.contentView = background
    }

    func hide() {
        timeout?.cancel()
        panel.orderOut(nil)
        label.stringValue = ""
    }

    func showCaption(_ text: String) {
        let line = Self.recentWords(text)
        guard !line.isEmpty, line != label.stringValue else { return }
        show(line)
    }

    nonisolated static func recentWords(_ text: String) -> String {
        var words = text.split(whereSeparator: \.isWhitespace).suffix(12)
        while words.count > 1 && words.joined(separator: " ").count > 78 {
            words = words.dropFirst()
        }
        return String(words.joined(separator: " ").suffix(78))
    }

    func show(_ text: String, persistent: Bool = false) {
        guard let screen = NSScreen.main else { return }
        timeout?.cancel()
        let bounds = screen.visibleFrame
        let pointSize: CGFloat = large ? 34 : 25
        label.font = .systemFont(ofSize: pointSize, weight: .semibold)
        let width = min(bounds.width * 0.84, pointSize * 39)
        let height = ceil(NSLayoutManager().defaultLineHeight(for: label.font!))
        var words = text.split(whereSeparator: \.isWhitespace)[...]
        // Keep the newest words visible as a phrase grows.
        while !words.isEmpty {
            label.stringValue = words.joined(separator: " ")
            let rect = (label.stringValue as NSString).boundingRect(
                with: NSSize(width: width - 12, height: 10000),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: label.font!])
            if rect.height <= height * 2 { break }
            words = words.dropFirst()
        }
        let size = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: height * 2 + 4))
        let w = min(width, ceil(size.width) + 10)
        let h = min(height * 2 + 4, ceil(size.height) + 2)
        let y = atTop ? bounds.maxY - h - 58 : bounds.minY + bounds.height * 0.085
        panel.setFrame(NSRect(x: bounds.midX - w / 2 - 18, y: y, width: w + 36, height: h + 20).integral,
                       display: true)
        label.frame = NSRect(x: 18, y: 10, width: w, height: h)
        panel.orderFrontRegardless()
        if !persistent {
            timeout = Task {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { hide() }
            }
        }
    }
}
