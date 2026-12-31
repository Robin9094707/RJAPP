import AVKit
import SwiftUI
import UIKit

/// The call lies in a window of its own: whatever sheet or page is open, it stays reachable and nothing underneath is closed.
@MainActor final class CallWindow {
    static let shared = CallWindow()
    private var window: UIWindow?
    func update(_ shown: Bool, app: AppState) {
        if shown {
            guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.session.role == .windowApplication && $0.activationState != .unattached }) else { return }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            let host = UIHostingController(rootView: CallScreen().environment(app).tint(LovePalette.pink)); host.view.backgroundColor = .clear
            let fresh = UIWindow(windowScene: scene); fresh.windowLevel = .normal + 5; fresh.backgroundColor = .clear; fresh.rootViewController = host; fresh.alpha = 0; fresh.isHidden = false; window = fresh
            UIView.animate(withDuration: 0.25) { fresh.alpha = 1 }
        } else if let old = window {
            window = nil; UIView.animate(withDuration: 0.25) { old.alpha = 0 } completion: { _ in old.isHidden = true; old.rootViewController = nil }
        }
    }
}

struct CallScreen: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var center = CallCenter.shared
    @State private var playing: CallCenter.Burst?
    private var over: Bool { if case .over = center.phase { true } else { false } }
    var body: some View {
        ZStack {
            CallSky(calm: still)
            VStack(spacing: 0) {
                HStack {
                    Button("Verkleinern", systemImage: "arrow.down.right.and.arrow.up.left") { center.shown = false }.labelStyle(.iconOnly).font(.body.weight(.semibold)).frame(width: 46, height: 46).glassEffect(.regular.interactive(), in: Circle()).accessibilityIdentifier("call-smaller")
                    Spacer()
                }.opacity(center.phase == .incoming || over ? 0 : 1).padding(.horizontal, 20).padding(.top, 6)
                Spacer(minLength: 10)
                CallFace(name: center.name, calm: still)
                Text(center.name).font(.system(size: 36, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 34).padding(.horizontal, 24)
                CallWords().padding(.top, 6)
                Spacer(minLength: 20)
                if center.phase == .active { effects.transition(.move(edge: .bottom).combined(with: .opacity)) }
                controls.padding(.top, 26).padding(.bottom, 22)
            }
            if let playing { CallBurst(burst: playing, calm: still) { if self.playing == playing { self.playing = nil } }.id(playing.number) }
        }
        .foregroundStyle(.white).environment(\.colorScheme, .dark).animation(.smooth(duration: 0.35), value: center.phase)
        .onChange(of: center.burst) { _, value in if let value { playing = value; if !value.mine { Haptics.impact(.medium) } } }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1).accessibilityIdentifier("call-screen")
    }
    private var effects: some View {
        GlassEffectContainer {
            HStack(spacing: 4) {
                ForEach(CallEffect.allCases) { effect in
                    Button { center.send(effect) } label: { Text(effect.emoji).font(.system(size: 27)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.lovePress).accessibilityLabel(effect.title + " senden").accessibilityIdentifier("call-effect-" + effect.rawValue)
                }
            }.padding(.horizontal, 10).padding(.vertical, 5).glassEffect(.regular.interactive(), in: Capsule())
        }.padding(.horizontal, 20)
    }
    @ViewBuilder private var controls: some View {
        if center.phase == .incoming {
            HStack {
                CallButton(title: "Ablehnen", symbol: "phone.down.fill", fill: .red) { center.hangUp() }.frame(maxWidth: .infinity)
                CallButton(title: "Annehmen", symbol: "phone.fill", fill: .green) { center.answer() }.frame(maxWidth: .infinity).accessibilityIdentifier("call-answer")
            }.padding(.horizontal, 24)
        } else {
            HStack(alignment: .top, spacing: 14) {
                CallButton(title: center.muted ? "Stumm" : "Mikrofon", symbol: center.muted ? "mic.slash.fill" : "mic.fill", on: center.muted) { center.toggleMute() }.accessibilityIdentifier("call-mute")
                CallButton(title: "Lautsprecher", symbol: "speaker.wave.3.fill", on: center.speaker) { center.toggleSpeaker() }.accessibilityIdentifier("call-speaker")
                VStack(spacing: 9) { CallRoutePicker().frame(width: 68, height: 68).glassEffect(.regular.interactive(), in: Circle()); Text("Ausgabe").font(.footnote.weight(.medium)) }.frame(maxWidth: .infinity).accessibilityLabel("Kopfhörer oder Lautsprecher wählen")
                CallButton(title: "Auflegen", symbol: "phone.down.fill", fill: .red) { center.hangUp() }.accessibilityIdentifier("call-end")
            }.padding(.horizontal, 18).disabled(over).opacity(over ? 0.35 : 1)
        }
    }
}
private struct CallButton: View {
    let title: String, symbol: String
    var on = false
    var fill: Color? = nil
    let act: () -> Void
    var body: some View {
        Button(action: act) {
            VStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 27, weight: .semibold)).contentTransition(.symbolEffect(.replace)).foregroundStyle(on ? Color.black : .white).frame(width: 68, height: 68)
                    .glassEffect(.regular.tint(fill ?? (on ? .white.opacity(0.92) : nil)).interactive(), in: Circle())
                Text(title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// What is happening, and how long already.
private struct CallWords: View {
    @State private var center = CallCenter.shared
    var body: some View {
        VStack(spacing: 7) {
            Group {
                switch center.phase {
                case .idle, .starting: Text("Verbinden …")
                case .ringing: Text(center.partnerRinging ? "Es klingelt …" : "Wird angerufen …")
                case .incoming: Text("RJ Love Anruf")
                case .joining: Text("Verbinden …")
                case .active: if let begun = center.begun { TimelineView(.periodic(from: begun, by: 1)) { Text(CallText.clock($0.date.timeIntervalSince(begun))).monospacedDigit().contentTransition(.numericText()) } }
                case .over(let reason): Text(reason == "elsewhere" ? "Auf einem anderen Gerät angenommen" : CallText.ended(reason, mine: center.mine, name: center.name) + (center.length > 0 ? " · " + CallText.clock(center.length) : ""))
                }
            }.font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.85)).transaction(value: center.phase) { $0.animation = nil }
            HStack(spacing: 8) {
                if center.phase == .active {
                    if center.partnerMuted { Label("\(center.name) ist stumm", systemImage: "mic.slash.fill") }
                    else if center.partnerOnWatch { Label("Auf der Apple Watch", systemImage: "applewatch") }
                    else if center.delay > 0.7 { Label("Langsames Netz", systemImage: "wifi.exclamationmark") }
                    else if !center.speaker, center.route != "iPhone", !center.route.isEmpty { Label(center.route, systemImage: "headphones") }
                }
            }.font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.7)).frame(height: 20)
        }.multilineTextAlignment(.center).padding(.horizontal, 24)
    }
}
/// The picture, with rings that follow both voices.
private struct CallFace: View {
    let name: String, calm: Bool
    @State private var center = CallCenter.shared
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm)) { time in
            let level = center.audio.levels, t = time.date.timeIntervalSinceReferenceDate, waiting = [.ringing, .incoming, .starting, .joining].contains(center.phase)
            ZStack {
                ForEach(0..<3, id: \.self) { ring in
                    let wave = (t / 2.4 + Double(ring) / 3).truncatingRemainder(dividingBy: 1)
                    Circle().stroke(.white.opacity(waiting && !calm ? (1 - wave) * 0.35 : 0), lineWidth: 1.5).frame(width: 158, height: 158).scaleEffect(1 + wave * 0.65)
                    Circle().fill(LovePalette.pink.opacity(0.22 - Double(ring) * 0.05)).frame(width: 158, height: 158).scaleEffect(1 + level.theirs * (0.16 + Double(ring) * 0.2))
                }
                Circle().stroke(LovePalette.cyan.opacity(0.75), lineWidth: 3).frame(width: 164, height: 164).scaleEffect(1 + level.mine * 0.1).opacity(level.mine > 0.04 ? 1 : 0)
                PartnerAvatar(name: name, size: 150).shadow(color: .black.opacity(0.35), radius: 22, y: 12)
            }
        }.frame(height: 190).accessibilityElement(children: .ignore).accessibilityLabel("Bild von \(name)")
    }
}
/// A night sky in the colours of the two, moving very slowly.
private struct CallSky: View {
    let calm: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: calm)) { time in
            let t = Float(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6_283)) * 0.25
            MeshGradient(width: 3, height: 3, points: [[0, 0], [0.5 + 0.12 * sin(t), 0], [1, 0], [0, 0.5 + 0.1 * cos(t)], [0.5 + 0.16 * cos(t * 0.8), 0.45 + 0.12 * sin(t * 0.9)], [1, 0.5 - 0.1 * sin(t)], [0, 1], [0.5 - 0.12 * cos(t), 1], [1, 1]],
                         colors: [Color(red: 0.16, green: 0.08, blue: 0.27), Color(red: 0.42, green: 0.13, blue: 0.36), Color(red: 0.14, green: 0.11, blue: 0.32), Color(red: 0.55, green: 0.15, blue: 0.35), Color(red: 0.38, green: 0.17, blue: 0.47), Color(red: 0.18, green: 0.16, blue: 0.42), Color(red: 0.07, green: 0.05, blue: 0.14), Color(red: 0.20, green: 0.08, blue: 0.24), Color(red: 0.05, green: 0.04, blue: 0.12)])
        }.ignoresSafeArea().accessibilityHidden(true)
    }
}
/// The effects both see at the same moment.
private struct CallBurst: View {
    let burst: CallCenter.Burst, calm: Bool
    let finished: () -> Void
    @State private var start = Date.now
    private var screen: ChatEffect? { switch burst.effect { case .heart: .hearts; case .kiss: .kisses; case .confetti: .confetti; case .fireworks: .fireworks; case .stars: .stars; case .hug, .laugh: nil } }
    var body: some View {
        if let screen { ChatScreenEffect(effect: screen, quiet: true, finished: finished) }
        else {
            TimelineView(.animation) { time in
                let t = time.date.timeIntervalSince(start), grow = min(1, t / 0.45), out = max(0, min(1, (2.6 - t) / 0.5))
                ZStack {
                    ForEach(0..<14, id: \.self) { i in
                        let way = Double(i) / 14 * 2 * .pi, far = (1 - exp(-1.8 * max(0, t - 0.25))) * (130 + Double(i % 3) * 45)
                        Text(burst.effect == .hug ? "💗" : "😂").font(.system(size: 26 + CGFloat(i % 3) * 8)).offset(x: cos(way) * far, y: sin(way) * far).opacity(calm ? 0 : t > 0.25 ? out : 0)
                    }
                    Text(burst.effect.emoji).font(.system(size: 170)).scaleEffect(calm ? 1 : grow * (1 + sin(t * (burst.effect == .laugh ? 18 : 6)) * 0.06)).rotationEffect(.degrees(calm || burst.effect == .hug ? 0 : sin(t * 18) * 7)).opacity(out)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.allowsHitTesting(false).accessibilityHidden(true).task { try? await Task.sleep(for: .seconds(2.6)); finished() }
        }
    }
}
private struct CallRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView { let view = AVRoutePickerView(); view.tintColor = .white; view.activeTintColor = .white; view.prioritizesVideoDevices = false; view.backgroundColor = .clear; return view }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// The call made small, at the top of every page.
struct CallPill: View {
    @State private var center = CallCenter.shared
    var body: some View {
        if center.busy, !center.shown {
            Button { center.shown = true } label: {
                HStack(spacing: 9) {
                    Image(systemName: center.muted ? "mic.slash.fill" : "phone.fill").symbolEffect(.pulse, options: .repeating, isActive: center.phase != .active)
                    if let begun = center.begun { TimelineView(.periodic(from: begun, by: 1)) { Text(CallText.clock($0.date.timeIntervalSince(begun))).monospacedDigit() } } else { Text(center.phase == .incoming ? "Ruft an" : "Klingelt …") }
                }.font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 11).glassEffect(.regular.tint(.green.opacity(0.85)).interactive(), in: Capsule())
            }.buttonStyle(.plain).transition(.move(edge: .top).combined(with: .opacity)).accessibilityLabel("Zurück zum Anruf mit \(center.name)").accessibilityIdentifier("call-pill")
        }
    }
}
/// Everything calls need on every page: the window, the pill, and what went wrong.
struct CallLayer: ViewModifier {
    @Environment(AppState.self) private var app
    @State private var center = CallCenter.shared
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) { CallPill() }.animation(.spring(duration: 0.4, bounce: 0.2), value: center.shown).animation(.spring(duration: 0.4, bounce: 0.2), value: center.busy)
            .onChange(of: center.shown, initial: true) { _, shown in CallWindow.shared.update(shown, app: app) }
            .alert("\(app.partner?.displayName ?? "Schatzi") hat gerade Ruhe", isPresented: Binding(get: { center.quiet != nil }, set: { if !$0 { center.quiet = nil } })) {
                Button("Trotzdem klingeln") { center.call(force: true) }; Button("Lieber nicht", role: .cancel) {}
            } message: { Text(center.quiet ?? "") }
            .alert("Anruf nicht möglich", isPresented: Binding(get: { center.problem != nil }, set: { if !$0 { center.problem = nil } })) { Button("Okay") {} } message: { Text(center.problem ?? "") }
            .onContinueUserActivity(CallRequests.types[0]) { CallRequests.handle($0) }.onContinueUserActivity(CallRequests.types[1]) { CallRequests.handle($0) }
    }
}

struct CallHistoryPage: View {
    @Environment(AppState.self) private var app
    @State private var calls: [CallRecord]?
    @State private var error: String?
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        List {
            Section { Button { CallCenter.shared.call() } label: { Label("\(name) anrufen", systemImage: "phone.fill").fontWeight(.semibold).foregroundStyle(.green) }.accessibilityIdentifier("history-call") } footer: { Text("Kostenlos über euren eigenen Server, im WLAN und unterwegs. Gespräche werden nie aufgenommen oder gespeichert, nur Uhrzeit und Dauer.") }
            if let calls {
                Section("Eure Anrufe") {
                    ForEach(calls) { call in
                        let mine = call.callerID == app.me?.id, missed = !mine && ["missed", "cancelled", "busy"].contains(call.reason), talked = call.seconds > 0
                        HStack(spacing: 13) {
                            Image(systemName: missed ? "phone.arrow.down.left.fill" : mine ? "phone.arrow.up.right.fill" : "phone.arrow.down.left.fill").foregroundStyle(missed ? .red : .secondary).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) { Text(talked ? (mine ? "Ausgehend" : "Eingehend") : CallText.ended(call.reason, mine: mine, name: name)).foregroundStyle(missed ? Color.red : .primary); if let date = call.createdAt.rjDate { Text(date.formatted(.dateTime.weekday(.wide).day().month().hour().minute())).font(.footnote).foregroundStyle(.secondary) } }
                            Spacer(); if talked { Text(CallText.clock(Double(call.seconds))).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
                        }.accessibilityElement(children: .combine)
                    }
                    if calls.isEmpty { Text("Noch keine Anrufe").foregroundStyle(.secondary) }
                }
            } else if let error { Section { Text(error).foregroundStyle(.secondary) } } else { Section { ProgressView().frame(maxWidth: .infinity) } }
        }.scrollContentBackground(.hidden).background(LoveBackground()).chatReturn().navigationTitle("Anrufe").navigationBarTitleDisplayMode(.inline)
            .task(id: CallCenter.shared.busy) { await load() }.refreshable { await load() }
    }
    private func load() async {
        do { calls = try await app.api.execute(app.api.request(path: "/v1/call/history", method: "GET"), as: CallHistory.self).calls; error = nil }
        catch { if calls == nil { self.error = app.features?.callsEnabled == true ? error.localizedDescription : "Anrufe klappen, sobald euer Server auf 13.10.0 aktualisiert ist." } }
    }
}
