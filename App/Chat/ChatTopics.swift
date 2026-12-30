import SwiftUI

struct ChatTopic: Decodable, Identifiable, Equatable { let name: String; var count: Int; var chosen: Bool; var id: String { name } }
struct ChatTopicList: Decodable { let tags: [ChatTopic] }
extension APIClient {
    func topics(of message: String? = nil) async throws -> [ChatTopic] { try await chat("/tags", message.map { ["message": $0] } ?? [:], as: ChatTopicList.self).tags }
    func setTopics(_ names: [String], message: String) async throws -> [ChatTopic] { try await chatPost("/messages/\(message)/tags", ["tags": names], as: ChatTopicList.self).tags }
}

/// Puts a message under one or more topics. The conversation itself looks the same afterwards.
struct ChatTopicSheet: View {
    let message: ChatMessage
    let done: (String) -> Void
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var topics: [ChatTopic] = []
    @State private var fresh = ""
    @State private var busy = false
    @State private var failure: String?
    private var name: String { fresh.replacingOccurrences(of: "#", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            List {
                Section { HStack { TextField("Neues Thema, z. B. Urlaub", text: $fresh).submitLabel(.done).onSubmit(add).accessibilityIdentifier("topic-new"); if !name.isEmpty { Button("Hinzufügen", action: add).disabled(name.count > 30) } } } footer: { Text(name.count > 30 ? "Höchstens 30 Zeichen." : "Themen gelten für euch beide. Im Chat ändert sich nichts, du findest alles unter „Geteilt › Themen“ und über die Suche.") }
                if !topics.isEmpty { Section("Eure Themen") { ForEach(topics) { topic in
                    Button { toggle(topic) } label: { HStack { Label(topic.name, systemImage: "tag.fill").foregroundStyle(Color.primary); Spacer(); Text("\(topic.count)").foregroundStyle(.secondary).monospacedDigit(); Image(systemName: topic.chosen ? "checkmark.circle.fill" : "circle").foregroundStyle(topic.chosen ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(.tertiary)) }.contentShape(Rectangle()) }.accessibilityAddTraits(topic.chosen ? .isSelected : [])
                } } }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.orange) }
            }
            .navigationTitle("Themen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Sichern", systemImage: "checkmark") { save() }.disabled(busy).accessibilityIdentifier("topic-save") } }
            .task { do { topics = try await app.api.topics(of: message.id) } catch { failure = error.localizedDescription } }
        }.presentationDetents([.medium, .large])
    }
    private func toggle(_ topic: ChatTopic) { if let index = topics.firstIndex(of: topic) { topics[index].chosen.toggle(); topics[index].count += topics[index].chosen ? 1 : -1; Haptics.selection() } }
    private func add() {
        guard !name.isEmpty, name.count <= 30 else { return }
        if let known = topics.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { if !topics[known].chosen { toggle(topics[known]) } } else { topics.insert(ChatTopic(name: name, count: 1, chosen: true), at: 0) }
        fresh = ""
    }
    private func save() {
        add(); busy = true; failure = nil
        Task { defer { busy = false }; do { _ = try await app.api.setTopics(topics.filter(\.chosen).map(\.name), message: message.id); done(topics.contains(where: \.chosen) ? "Thema gesichert" : "Ohne Thema"); dismiss() } catch { failure = error.localizedDescription } }
    }
}

/// All topics, and below them the messages of the chosen one.
struct ChatTopicBrowser: View {
    @Environment(AppState.self) private var app
    @State private var topics: [ChatTopic] = []
    @State private var chosen: String?
    @State private var found: [ChatMessage] = []
    @State private var more = false
    @State private var loading = true
    private var partner: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if app.features?.tagsEnabled != true { ContentUnavailableView("Noch nicht verfügbar", systemImage: "server.rack", description: Text("Themen brauchen auf eurem Server die Version 13.0.1.")) }
            else if topics.isEmpty { if loading { ProgressView().frame(maxWidth: .infinity).padding(40) } else { ContentUnavailableView("Noch keine Themen", systemImage: "tag", description: Text("Halte im Chat eine Nachricht gedrückt und tippe auf „Thema“. Alles zum selben Thema findest du dann hier.")) } }
            else {
                ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(topics) { topic in Button { chosen = topic.name } label: { HStack(spacing: 6) { Text(topic.name); Text("\(topic.count)").monospacedDigit().opacity(0.7) }.font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9).foregroundStyle(chosen == topic.name ? .white : .primary).background(chosen == topic.name ? AnyShapeStyle(LovePalette.violet) : AnyShapeStyle(LoveSurface.card), in: Capsule()) }.buttonStyle(.lovePress).accessibilityAddTraits(chosen == topic.name ? .isSelected : []) } }.padding(.horizontal, 18) }.scrollIndicators(.hidden).padding(.horizontal, -18)
                LazyVStack(spacing: 0) { ForEach(found) { message in
                    Button { app.openOriginal("chat", message.id) } label: { ChatResultRow(message: message, name: partner) }.buttonStyle(.plain)
                    if message.id != found.last?.id { Divider().padding(.leading, 52) }
                } }.padding(.horizontal, 14).padding(.vertical, 4).background(LoveSurface.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                if more { Button("Mehr laden") { Task { await load(fresh: false) } }.buttonStyle(.glass).frame(maxWidth: .infinity).disabled(loading) }
            }
        }
        .task { topics = (try? await app.api.topics()) ?? []; if chosen == nil { chosen = topics.first?.name }; if topics.isEmpty { loading = false } }
        .task(id: chosen) { if chosen != nil { await load(fresh: true) } }
    }
    private func load(fresh: Bool) async {
        guard let chosen else { return }
        loading = true; defer { loading = false }; if fresh { found = []; more = false }
        guard let page = try? await app.api.chat("/shared", ["kind": "tag", "tag": chosen, "offset": String(found.count)], as: ChatFindings.self), chosen == self.chosen, !Task.isCancelled else { return }
        found += page.messages; more = page.hasMore
    }
}
