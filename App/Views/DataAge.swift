import SwiftUI

/// What can be refreshed on its own, and after how long it counts as old.
enum DataPart: String, CaseIterable, Identifiable {
    case battery, location, health
    var id: String { rawValue }
    var title: String { switch self { case .battery: "Akku und Gerät"; case .location: "Standort"; case .health: "Gesundheit" } }
    var symbol: String { switch self { case .battery: "battery.75percent"; case .location: "location.fill"; case .health: "heart.fill" } }
    var limit: TimeInterval { switch self { case .battery: 3600; case .location: 5400; case .health: 4 * 3600 } }
    /// Nothing where the other one shares nothing.
    func date(_ presence: PresencePayload?) -> Date? {
        switch self {
        case .battery: (presence?.updatedAt ?? presence?.reportedAt)?.rjDate
        case .location: presence?.locationSharing == true ? presence?.locationTimestamp?.rjDate : nil
        case .health: presence?.healthUpdatedAt?.rjDate
        }
    }
    func old(_ presence: PresencePayload?, now: Date = .now) -> Bool { date(presence).map { now.timeIntervalSince($0) > limit } ?? false }
}
enum AgeText {
    static func words(_ date: Date, now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(date), calendar = Calendar.current
        if seconds < 60 { return "gerade eben" }
        if seconds < 3600 { return "vor \(Int(seconds / 60)) Min." }
        if calendar.isDate(date, inSameDayAs: now) { return "von " + JourneyText.time(date) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "von gestern, " + JourneyText.time(date) }
        return "vom " + date.formatted(.dateTime.day().month(.defaultDigits)) + ", " + JourneyText.time(date)
    }
}

/// One question at a time for each part, shared by every page that shows it.
@MainActor @Observable final class PartRefresh {
    static let shared = PartRefresh()
    enum State: Equatable { case asking, fresh, silent }
    private(set) var states: [DataPart: State] = [:]
    @ObservationIgnored private var asked: [DataPart: Date] = [:]
    @ObservationIgnored private var fading: [DataPart: Task<Void, Never>] = [:]

    /// By itself only now and then. By hand always.
    func quietly(_ part: DataPart, _ app: AppState) {
        guard app.features?.pulseEnabled == true, part.old(app.partner?.presence), asked[part].map({ Date.now.timeIntervalSince($0) > 600 }) ?? true else { return }
        ask(part, app)
    }
    func ask(_ part: DataPart, _ app: AppState, byHand: Bool = false) {
        guard states[part] != .asking else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { states[part] = .asking; Task { try? await Task.sleep(for: .seconds(1.5)); finish(part, .silent) }; return }
        #endif
        states[part] = .asking; fading[part]?.cancel(); asked[part] = .now
        Task {
            let begun = Date.now, before = part.date(app.partner?.presence)
            do {
                let answer = try await app.api.refreshPartnerProfile(app.features?.pulseEnabled == true ? part : nil)
                if part == .location { _ = try? await app.api.liveLocation(true, once: true) }
                var cursor = answer.cursor
                while Date.now.timeIntervalSince(begun) < 25 {
                    let next = try await app.api.partnerPresence(after: cursor, wait: 8)
                    if let presence = next.presence {
                        app.receivePartnerPresence(presence)
                        if let date = part.date(presence), date > before ?? .distantPast, date > begun.addingTimeInterval(-20) {
                            if byHand { Haptics.success() }
                            finish(part, .fresh); return
                        }
                    }
                    cursor = next.cursor ?? cursor
                    if next.presence == nil { try await Task.sleep(for: .milliseconds(400)) }
                }
                finish(part, .silent)
            } catch { finish(part, .silent) }
        }
    }
    private func finish(_ part: DataPart, _ state: State) {
        withAnimation(.smooth(duration: 0.3)) { states[part] = state }
        fading[part] = Task { try? await Task.sleep(for: .seconds(state == .fresh ? 4 : 30)); if !Task.isCancelled { withAnimation(.smooth(duration: 0.3)) { states[part] = nil } } }
    }
}

/// "Stand vor 5 Min." with the arrow that asks for a new one. Orange once it may no longer be true.
struct StandLine: View {
    let part: DataPart
    var after: () async -> Void = {}
    @Environment(AppState.self) private var app
    @State private var store = PartRefresh.shared
    private var presence: PresencePayload? { app.partner?.presence }
    var body: some View {
        if let date = part.date(presence) {
            TimelineView(.periodic(from: .now, by: 20)) { line in
                let state = store.states[part], old = part.old(presence, now: line.date)
                Button { Haptics.impact(.soft); store.ask(part, app, byHand: true) } label: {
                    HStack(spacing: 7) {
                        if old, state == nil { Image(systemName: "clock.badge.exclamationmark").foregroundStyle(.orange) }
                        Text(words(date, state, line.date)).lineLimit(1).fixedSize().contentTransition(.opacity)
                        if state == .asking { ProgressView().controlSize(.mini) } else { Image(systemName: state == .fresh ? "checkmark" : "arrow.clockwise").fontWeight(.bold).contentTransition(.symbolEffect(.replace)) }
                    }
                    .font(.caption.weight(.medium)).foregroundStyle(state == .fresh ? AnyShapeStyle(.green) : old || state == .silent ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .padding(.horizontal, 11).padding(.vertical, 7).background((old && state != .fresh ? Color.orange : .gray).opacity(0.13), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.lovePress).disabled(state == .asking).accessibilityLabel(part.title + ", " + words(date, state, line.date)).accessibilityHint("Aktualisieren").accessibilityIdentifier("stand-" + part.rawValue)
            }
            .task { store.quietly(part, app) }
            .onChange(of: store.states[part]) { _, state in if state == .fresh { Task { await after() } } }
        }
    }
    private func words(_ date: Date, _ state: PartRefresh.State?, _ now: Date) -> String {
        switch state {
        case .asking: "Wird gefragt …"
        case .fresh: "Gerade aktualisiert"
        case .silent: "Keine Antwort · Stand " + AgeText.words(date, now: now)
        case nil: "Stand " + AgeText.words(date, now: now)
        }
    }
}

/// Only there when something may no longer be true: what it is, from when, and that the app keeps trying.
struct OldDataCard: View {
    @Environment(AppState.self) private var app
    @State private var store = PartRefresh.shared
    private var presence: PresencePayload? { app.partner?.presence }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { line in
            let old = DataPart.allCases.filter { $0.old(presence, now: line.date) }
            if !old.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        LoveIcon(symbol: "clock.badge.exclamationmark", tint: .orange, size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Nicht mehr ganz aktuell").font(.subheadline.weight(.semibold))
                            Text(app.features?.pulseEnabled == false ? "Tippe auf den Pfeil, um nachzufragen." : "RJ Love fragt \(name)s iPhone von selbst immer wieder.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    ForEach(old) { part in
                        HStack { Label(part.title, systemImage: part.symbol).font(.subheadline); Spacer(minLength: 6); StandLine(part: part) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).loveCard().accessibilityIdentifier("old-data")
            }
        }
    }
}
