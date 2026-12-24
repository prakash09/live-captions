import AppKit
import AVFoundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let overlay = Overlay()
    private let recognizer = Recognizer()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var session: Task<Void, Never>?
    private var capture: Capture?
    private var mic = false
    private var automatic = true
    private var status = "Paused"

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)
        start()
    }

    func applicationWillTerminate(_ notification: Notification) { stop() }

    private func menu() {
        let running = session != nil
        let icon = running ? "captions.bubble.fill" : "captions.bubble"
        item.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: "Live Captions")
        item.button?.toolTip = "Live Captions · " + status
        let menu = NSMenu()
        func option(_ text: String, _ selector: Selector?, _ checked: Bool = false, key: String = "") {
            let entry = menu.addItem(withTitle: text, action: selector, keyEquivalent: key)
            entry.target = self
            entry.state = checked ? .on : .off
        }
        option("Live Captions · " + status, nil)
        option(running ? "Pause captions" : "Start captions", #selector(toggle))
        menu.addItem(.separator())
        option("Mac audio · browsers and apps", #selector(useMac), !mic)
        option("Microphone · nearby speech", #selector(useMic), mic)
        menu.addItem(.separator())
        option("Auto-detect → English · Cohere", #selector(auto), automatic)
        option("English only · Parakeet", #selector(english), !automatic)
        menu.addItem(.separator())
        option("Larger subtitles", #selector(size), overlay.large)
        option("Show at top", #selector(position), overlay.atTop)
        option("Audio permissions…", #selector(permissions))
        menu.addItem(.separator())
        option("Quit Live Captions", #selector(quit), key: "q")
        item.menu = menu
    }

    @objc private func toggle() { if session == nil { start() } else { stop() } }
    @objc private func useMac() { mic = false; start() }
    @objc private func useMic() { mic = true; start() }
    @objc private func auto() { automatic = true; start() }
    @objc private func english() { automatic = false; start() }
    @objc private func size() { overlay.large.toggle(); overlay.show("English subtitles"); menu() }
    @objc private func position() { overlay.atTop.toggle(); overlay.show("English subtitles"); menu() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func permissions() {
        let pane = mic ? "Privacy_Microphone" : "Privacy_ScreenCapture"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane)!)
    }

    private func stop() {
        session?.cancel()
        session = nil
        capture?.stop()
        capture = nil
        overlay.hide()
        status = "Paused"
        menu()
        Task { await recognizer.stop() }
    }

    private func start() {
        if session != nil { stop() }
        status = "Starting"
        overlay.show("Starting Live Captions…", persistent: true)
        session = Task { [automatic, mic] in
            do {
                if mic, !(await AVCaptureDevice.requestAccess(for: .audio)) {
                    throw CaptionError("Allow Microphone access, then start captions again.")
                }
                try Task.checkCancellation()
                try await recognizer.prepare(automatic: automatic, resources: Bundle.main.resourceURL!)
                try Task.checkCancellation()
                let source = Capture()
                capture = source
                let (frames, rate) = try source.start(mic: mic)
                status = mic ? "Microphone" : "Mac audio"
                menu()
                overlay.show("Listening to \(status.lowercased())  ·  English subtitles")
                let stream = Self.windows(frames, rate: rate, automatic: automatic)
                for try await window in stream {
                    try Task.checkCancellation()
                    guard let caption = try await recognizer.caption(window) else { continue }
                    try Task.checkCancellation()
                    let current = (mic ? "Microphone" : "Mac audio") + " · " + caption.engine.rawValue
                    if status != current { status = current; menu() }
                    overlay.showCaption(caption.text)
                }
            } catch {
                guard !Task.isCancelled else { return }
                stop()
                status = "Stopped · check audio or model"
                menu()
                overlay.show(error.localizedDescription)
            }
        }
        menu()
    }

    nonisolated private static func windows(_ frames: AsyncStream<[Float]>, rate: Double, automatic: Bool)
        -> AsyncThrowingStream<[Float], Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { sink in
            let task = Task.detached(priority: .userInitiated) {
                do {
                    let converter = try Resampler(rate: rate)
                    var windows = SpeechWindows(automatic: automatic)
                    for await frame in frames {
                        if let window = windows.append(try converter.convert(frame)) { sink.yield(window) }
                    }
                    sink.finish()
                } catch { sink.finish(throwing: error) }
            }
            sink.onTermination = { _ in task.cancel() }
        }
    }
}

@main
enum LiveCaptions {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
