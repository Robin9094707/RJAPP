import SwiftUI

extension APIClient {
    func choosePlaceSource(_ source: String) async throws {
        struct Answer: Decodable { let source: String }
        _ = try await execute(try request(path: "/v1/presence/source", method: "POST", body: JSONEncoder().encode(["source": source])), as: Answer.self)
    }
}

/// A small watch beside the other signs in the chat: connected, or apart from the iPhone. In words in the profiles.
struct WatchApartSymbol: View {
    let watch: PresencePayload.Watch?
    var body: some View {
        if let watch { Image(systemName: watch.symbol).foregroundStyle(watch.alone ? LovePalette.cyan : Color.secondary).accessibilityLabel(watch.words).accessibilityIdentifier(watch.apart == true ? "watch-apart" : "watch-linked") }
    }
}
struct WatchApartLine: View {
    let watch: PresencePayload.Watch?
    var body: some View {
        if let watch, watch.apart == true {
            Label { Text(words(watch)) } icon: { Image(systemName: watch.symbol) }
                .font(.footnote.weight(.semibold)).foregroundStyle(watch.alone ? AnyShapeStyle(LovePalette.cyan) : AnyShapeStyle(.secondary)).accessibilityElement(children: .combine).accessibilityIdentifier("watch-apart-line")
        }
    }
    private func words(_ watch: PresencePayload.Watch) -> String {
        var text = watch.words + OfflineText.since(watch.since?.rjDate)
        if watch.alone, let battery = watch.battery { text += " · \(battery) %" }
        return text
    }
}

/// Whose place is shown. Only there when the other one has a watch with RJ Love.
struct PlaceSourcePicker: View {
    @Environment(AppState.self) private var app
    @State private var chosen: String?
    @State private var problem: String?
    private var presence: PresencePayload? { app.partner?.presence }
    var body: some View {
        if let watch = presence?.watch, presence?.locationSharing == true, let known = watch.choice {
            VStack(alignment: .leading, spacing: 7) {
                Picker("Standort von", selection: Binding { chosen ?? known } set: { choose($0) }) {
                    Text("Automatisch").tag("auto")
                    Text("Apple Watch").tag("watch")
                    Text("iPhone").tag("phone")
                }.pickerStyle(.segmented).accessibilityIdentifier("place-source")
                Label(problem ?? hint(watch, chosen ?? known), systemImage: watch.source == "watch" ? "applewatch" : "iphone").font(.caption).foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)).contentTransition(.opacity)
            }.onChange(of: known) { chosen = nil }
        }
    }
    private func hint(_ watch: PresencePayload.Watch, _ choice: String) -> String {
        if watch.apart != true, watch.source == "watch" { return choice == "watch" ? "Ort der Apple Watch" : "Ort der Apple Watch, das iPhone antwortet gerade nicht" }
        if watch.apart != true, choice == "watch", app.features?.watchLocateEnabled == true { return "Uhr und iPhone sind zusammen. Mit „Ort aktualisieren“ fragst du die Apple Watch" }
        if watch.apart != true { return "Uhr und iPhone sind zusammen" }
        if watch.source == "watch" { return choice == "watch" && watch.worn != true ? "Ort der Uhr, sie wird gerade nicht getragen" : "Ort der Uhr, sie meldet sich ab und zu" }
        return choice == "watch" ? "Von der Uhr gibt es noch keinen Ort, deshalb der vom iPhone" : "Ort des iPhones"
    }
    private func choose(_ source: String) {
        guard source != chosen ?? presence?.watch?.choice else { return }
        Haptics.selection(); chosen = source; problem = nil
        Task {
            do {
                try await app.api.choosePlaceSource(source)
                if let presence = try await app.api.partnerPresence(after: nil, wait: 0).presence { app.receivePartnerPresence(presence) }
            } catch { chosen = nil; problem = "Das hat gerade nicht geklappt." }
        }
    }
}

/// One watch: is it there, when was it last heard of, and what is allowed on it.
struct WatchCheckRows: View {
    let watch: PresencePayload.Watch?
    let mine: Bool
    var body: some View {
        head
        if let watch {
            if let check = watch.check {
                ForEach(check.rights) { row($0) }
                if let words = watch.networkWords { LabeledContent("Verbindung", value: words) }
                facts(check)
                if check.rights.contains(where: { !$0.fine && $0.answer != "none" }) { hint }
            } else {
                Text(mine ? "Was erlaubt ist, erscheint hier, sobald du RJ Love 13.4.1 auf der Uhr öffnest." : "Was erlaubt ist, erscheint hier, sobald dort RJ Love 13.4.1 auf der Uhr geöffnet wird.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var head: some View {
        HStack(spacing: 13) {
            Image(systemName: watch?.symbol ?? "applewatch.slash").font(.title2).foregroundStyle(watch == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(LovePalette.pink)).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(watch?.words ?? "Keine Apple Watch verbunden").font(.headline)
                Text(WatchCheckRows.seen(watch) ?? "RJ Love auf der Uhr öffnen, dann erscheint sie hier.").font(.footnote).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 4).accessibilityElement(children: .combine).accessibilityIdentifier(mine ? "watch-check-mine" : "watch-check-partner")
    }
    static func seen(_ watch: PresencePayload.Watch?) -> String? {
        guard let watch else { return nil }
        if watch.online == true { return "RJ Love ist dort gerade offen" }
        guard let date = watch.seen?.rjDate else { return "RJ Love läuft auf der Uhr" }
        return "Zuletzt gemeldet " + (date.timeIntervalSinceNow > -90 ? "gerade eben" : date.formatted(.relative(presentation: .named)))
    }
    private func row(_ right: PresencePayload.Watch.Check.Right) -> some View {
        HStack(spacing: 13) {
            Image(systemName: right.symbol).foregroundStyle(LovePalette.pink).frame(width: 30)
            VStack(alignment: .leading, spacing: 1) { Text(right.id); Text(right.need).font(.footnote).foregroundStyle(.secondary) }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Image(systemName: right.fine ? "checkmark.circle.fill" : right.answer == "no" ? "xmark.circle.fill" : right.answer == "inUse" ? "exclamationmark.circle.fill" : "questionmark.circle.fill")
                    .foregroundStyle(right.fine ? .green : right.answer == "no" ? .red : .orange)
                Text(right.words).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            }
        }.accessibilityElement(children: .combine)
    }
    @ViewBuilder private func facts(_ check: PresencePayload.Watch.Check) -> some View {
        if let battery = check.battery { LabeledContent("Akku der Uhr", value: "\(battery) %" + (check.charging == true ? ", lädt" : "")) }
        if let system = check.system { LabeledContent("watchOS", value: system) }
        if let version = check.version { LabeledContent("RJ Love", value: version) }
    }
    private var hint: some View {
        Text(mine ? "Ändern: Mitteilungen in der Watch-App auf dem iPhone unter „Mitteilungen“. Alles andere auf der Uhr unter Einstellungen, Datenschutz & Sicherheit." : "Ändern lässt sich das nur auf der Uhr selbst. „Noch nicht gefragt“ ist normal, solange die Funktion dort noch nicht benutzt wurde.").font(.footnote).foregroundStyle(.secondary)
    }
}

/// Both watches below each other. Each of the two sees the same.
struct WatchCheckSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section(app.partner?.displayName ?? "Schatzi") { WatchCheckRows(watch: app.partner?.presence?.watch, mine: false) }
                Section { WatchCheckRows(watch: app.myStatus?.watch, mine: true) } header: { Text("Du") } footer: { Text("Ihr seht beide dasselbe. Die Angaben kommen von der Uhr selbst.") }
            }.navigationTitle("Apple Watch").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }.presentationDetents([.medium, .large])
    }
}
