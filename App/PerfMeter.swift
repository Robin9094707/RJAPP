#if DEBUG
import QuartzCore
import UIKit

/// `--perf=<page>`: opens a page, scrolls it down and up twice and writes down how long the main thread was busy at a stretch.
/// `--perf=mic`: presses the microphone instead. Only for the simulator, never part of a release.
@MainActor final class PerfMeter: NSObject {
    static let shared = PerfMeter()
    private var spans: [String: [Double]] = [:]
    private var part = ""
    private var woke = 0.0
    private var link: CADisplayLink?
    private weak var list: UIScrollView?
    private var began = 0.0, lastStep: Double?, late = 0, steps = 0
    /// Moves the list like a finger. Otherwise the chat thinks nobody touches it and holds on to its end.
    static var touching = false

    func start(_ app: AppState) {
        guard let page = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--perf=") })?.dropFirst(7) else { return }
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.allActivities.rawValue, true, 0) { _, activity in
            MainActor.assumeIsolated {
                if activity == .afterWaiting { self.woke = CACurrentMediaTime() }
                else if activity == .beforeWaiting, self.woke > 0, !self.part.isEmpty { self.spans[self.part, default: []].append((CACurrentMediaTime() - self.woke) * 1000) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        Task {
            try? await Task.sleep(for: .seconds(4))
            if page == "plus" {
                for step in 0..<4 { part = step % 2 == 0 ? "plus auf" : "plus zu"; NotificationCenter.default.post(name: .init("rj-perf-plus"), object: nil); try? await Task.sleep(for: .seconds(1.2)) }
            } else if page == "mic" {
                part = "druck"; NotificationCenter.default.post(name: .init("rj-perf-mic"), object: "press"); try? await Task.sleep(for: .seconds(2))
                part = "loslassen"; NotificationCenter.default.post(name: .init("rj-perf-mic"), object: "release"); try? await Task.sleep(for: .seconds(2))
            } else {
                part = "oeffnen"; if let place = HomeQuickAction(rawValue: String(page)) { app.open(place) }
                try? await Task.sleep(for: .seconds(1.2))
                Self.touching = true; part = "scrollen"; scroll(); try? await Task.sleep(for: .seconds(6)); link?.invalidate(); Self.touching = false
                part = "ruhe"; try? await Task.sleep(for: .seconds(6))
            }
            part = ""; report()
        }
    }
    private func scroll() {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        func lists(_ view: UIView) -> [UIScrollView] { (view as? UIScrollView).map { [$0] } ?? view.subviews.flatMap(lists) }
        list = window.flatMap { lists($0).filter { $0.window != nil && $0.bounds.height > 400 }.last }
        began = CACurrentMediaTime(); link = CADisplayLink(target: self, selector: #selector(step)); link?.add(to: .main, forMode: .common)
    }
    @objc private func step() {
        guard let list else { return }
        if let chat = list as? ChatListView {
            // A strong flick: three seconds up, three seconds down, however much is loaded meanwhile.
            let now = CACurrentMediaTime(), away = now - began, step = min(0.05, now - (lastStep ?? now)) * 4000; lastStep = now
            if step > 0.03 * 4000 { late += 1 }; steps += 1
            chat.contentOffset.y += away < 3 ? -step : min(step, chat.gap); return
        }
        let top = -list.adjustedContentInset.top, bottom = max(top, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height)
        let wave = (1 - cos((CACurrentMediaTime() - began) / 3 * 2 * .pi)) / 2
        list.contentOffset.y = top + (bottom - top) * wave
    }
    private func report() {
        let text = spans.sorted { $0.key < $1.key }.map { name, all in
            "\(name): laengste \(all.sorted(by: >).prefix(5).map { String(format: "%.0f", $0) }.joined(separator: "/")) ms, ueber 8 ms: \(all.filter { $0 > 8 }.count), ueber 16 ms: \(all.filter { $0 > 16 }.count), Summe \(Int(all.reduce(0, +))) ms"
        }.joined(separator: "\n") + (steps > 0 ? "\nBilder \(steps), spaet \(late)" : "")
        try? text.write(to: URL.documentsDirectory.appending(path: "perf.txt"), atomically: true, encoding: .utf8)
    }
}
#endif
