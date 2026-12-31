import SwiftUI

extension APIClient {
    func choosePlaceSource(_ source: String) async throws {
        struct Answer: Decodable { let source: String }
        _ = try await execute(try request(path: "/v1/presence/source", method: "POST", body: JSONEncoder().encode(["source": source])), as: Answer.self)
    }
}

/// Watch and iPhone are apart: small beside the other signs in the chat, in words in the profiles.
struct WatchApartSymbol: View {
    let watch: PresencePayload.Watch?
    var body: some View {
        if let watch, watch.apart == true { Image(systemName: watch.symbol).foregroundStyle(watch.alone ? LovePalette.cyan : Color.secondary).accessibilityLabel(watch.words).accessibilityIdentifier("watch-apart") }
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
                    Label("Uhr", systemImage: "applewatch").tag("watch")
                    Label("iPhone", systemImage: "iphone").tag("phone")
                }.pickerStyle(.segmented).accessibilityIdentifier("place-source")
                Label(problem ?? hint(watch, chosen ?? known), systemImage: watch.source == "watch" ? "applewatch" : "iphone").font(.caption).foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)).contentTransition(.opacity)
            }.onChange(of: known) { chosen = nil }
        }
    }
    private func hint(_ watch: PresencePayload.Watch, _ choice: String) -> String {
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
