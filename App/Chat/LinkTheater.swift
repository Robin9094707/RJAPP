import AVKit
import SafariServices
import SwiftUI
import WebKit

/// Every link stays inside the app: what can be played opens in the theater, every other page in a page above the chat.
@MainActor enum LinkDoor {
    /// These belong to iOS itself.
    private static let outside = ["testflight.apple.com", "apps.apple.com", "itunes.apple.com", "beta.itunes.apple.com", "maps.apple.com", "facetime.apple.com", "app.plex.tv", "wallet.apple.com"]
    static func takes(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased()) && !outside.contains(url.host()?.lowercased() ?? "") }
    private static weak var shown: UIViewController?
    private static var top: UIViewController? {
        var found = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let next = found?.presentedViewController, !next.isBeingDismissed { found = next }
        return found
    }
    static func open(_ url: URL) {
        guard takes(url), let top else { UIApplication.shared.open(url); return }
        top.view.window?.endEditing(true)
        guard let video = LinkVideo.find(url) else { page(url); return }
        ChatAudio.shared.pause()
        let theater = UIHostingController(rootView: LinkTheater(url: url, video: video))
        theater.modalPresentationStyle = .overFullScreen; theater.view.backgroundColor = .clear; theater.modalTransitionStyle = .crossDissolve
        shown = theater; top.present(theater, animated: true)
    }
    static func page(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased()), let top else { return }
        let page = SFSafariViewController(url: url); page.preferredControlTintColor = UIColor(LovePalette.pink); page.dismissButtonStyle = .close
        shown = page; top.present(page, animated: true)
    }
    static func close() { shown?.presentingViewController?.dismiss(animated: true); shown = nil }
    static var action: OpenURLAction { OpenURLAction { url in guard takes(url) else { return .systemAction }; open(url); return .handled } }
}

/// The player over the whole screen. Pulling it down closes it, and with it everything it has loaded.
private struct LinkTheater: View {
    let url: URL
    @State var video: LinkVideo
    @State private var title: String?
    @State private var failed = false
    @State private var pull: CGFloat = 0
    @State private var movie: AVPlayer?
    init(url: URL, video: LinkVideo) { self.url = url; _video = State(initialValue: video); _title = State(initialValue: ChatLinks.shared.peek(url)?.title) }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                round("xmark", "Schließen") { LinkDoor.close() }
                VStack(spacing: 1) { Text(title ?? video.service).font(.subheadline.weight(.semibold)).lineLimit(1); if title != nil { Text(video.service).font(.caption).opacity(0.65) } }.frame(maxWidth: .infinity)
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up").font(.headline).frame(width: 44, height: 44) }.glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel("Teilen")
            }.padding(.horizontal, 14).padding(.vertical, 8).contentShape(Rectangle()).gesture(closing)
            GeometryReader { room in stage(room.size).frame(maxWidth: .infinity, maxHeight: .infinity) }
            Button { LinkDoor.page(url) } label: { Label("Ganze Seite öffnen", systemImage: "safari").font(.subheadline.weight(.semibold)).padding(.horizontal, 18).frame(height: 46) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule()).padding(.vertical, 10)
        }
        .foregroundStyle(.white).offset(y: pull).background(Color.black.opacity(max(0.3, 1 - pull / 500)).ignoresSafeArea()).environment(\.colorScheme, .dark)
        .task {
            if video.player == .unresolved { if let found = await LinkVideo.resolve(url) { video = found.1 } else { failed = true } }
            if case .file(let file) = video.player { if !AudioSessionGate.recording { AudioSessionGate.settle(); try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback) }; let player = AVPlayer(url: file); movie = player; player.play() }
            if title == nil { title = await ChatLinks.shared.card(url).title }
        }
        .onDisappear { movie?.pause(); movie = nil }
    }
    private var closing: some Gesture { DragGesture().onChanged { pull = max(0, $0.translation.height) }.onEnded { if $0.predictedEndTranslation.height > 220 { LinkDoor.close() } else { withAnimation(.spring(duration: 0.3)) { pull = 0 } } } }
    private func round(_ symbol: String, _ name: String, _ act: @escaping () -> Void) -> some View { Button(action: act) { Image(systemName: symbol).font(.headline).frame(width: 44, height: 44).contentShape(Circle()) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel(name) }
    @ViewBuilder private func stage(_ room: CGSize) -> some View {
        let size = switch video.shape { case .wide: CGSize(width: room.width, height: min(room.height, room.width * 9 / 16)); case .sound: CGSize(width: min(room.width - 28, 480), height: min(room.height, 352)); case .tall, .page: room }
        if failed { ContentUnavailableView("Hier nicht abspielbar", systemImage: "play.slash", description: Text("Öffne die ganze Seite, sie bleibt in der App.")) }
        else {
            switch video.player {
            case .frame(let address): LinkPlayer(address: address).frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: video.shape == .sound ? 16 : 0))
            case .file: if let movie { VideoPlayer(player: movie).frame(width: size.width, height: video.shape == .sound ? 200 : room.height) }
            case .unresolved: ProgressView().controlSize(.large).tint(.white)
            }
        }
    }
}

/// The official player of a service. Nothing in it may leave the app: a tapped link opens as a page above it.
private struct LinkPlayer: UIViewRepresentable {
    let address: URL
    func makeCoordinator() -> Guard { Guard() }
    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.allowsInlineMediaPlayback = true; setup.mediaTypesRequiringUserActionForPlayback = []; setup.allowsPictureInPictureMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: setup)
        view.navigationDelegate = context.coordinator; view.uiDelegate = context.coordinator
        view.isOpaque = false; view.backgroundColor = .black; view.scrollView.backgroundColor = .black; view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.isScrollEnabled = false
        let source = address.absoluteString.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "%22")
        view.loadHTMLString("<!doctype html><meta name=viewport content=\"width=device-width,initial-scale=1\"><meta name=referrer content=strict-origin-when-cross-origin><style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style><iframe src=\"\(source)\" allow=\"autoplay; encrypted-media; fullscreen; picture-in-picture; clipboard-write\" referrerpolicy=strict-origin-when-cross-origin allowfullscreen></iframe>", baseURL: URL(string: "https://" + LinkVideo.home))
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Guard) { view.stopLoading(); view.loadHTMLString("", baseURL: nil) }
    final class Guard: NSObject, WKNavigationDelegate, WKUIDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            guard ["http", "https", "about", "blob", "data"].contains(url.scheme?.lowercased()) else { decisionHandler(.cancel); return }
            if action.navigationType == .linkActivated, action.targetFrame?.isMainFrame != false { decisionHandler(.cancel); LinkDoor.page(url); return }
            decisionHandler(.allow)
        }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url { LinkDoor.page(url) }
            return nil
        }
    }
}
