import SwiftUI

struct ChatTopic: Decodable, Identifiable, Equatable { let name: String; var count: Int; var chosen: Bool; var id: String { name } }
struct ChatTopicList: Decodable { let tags: [ChatTopic] }
extension APIClient {
    func topics(of message: String? = nil) async throws -> [ChatTopic] { try await chat("/tags", message.map { ["message": $0] } ?? [:], as: ChatTopicList.self).tags }
    func setTopics(_ names: [String], message: String) async throws -> [ChatTopic] { try await chatPost("/messages/\(message)/tags", ["tags": names], as: ChatTopicList.self).tags }
    /// From server 13.13.0. The answer also says under which name it now is: an equal topic takes the other one in.
    func renameTopic(_ name: String, to new: String) async throws -> (topics: [ChatTopic], name: String) { struct Answer: Decodable { let tags: [ChatTopic]; let name: String }; let answer = try await chatPost("/tags/rename", ["name": name, "to": new], as: Answer.self); return (answer.tags, answer.name) }
    func deleteTopic(_ name: String) async throws -> [ChatTopic] { try await chatPost("/tags/delete", ["name": name], as: ChatTopicList.self).tags }
}

/// Renames and deletes topics. The messages themselves are never touched.
struct TopicEditing: ViewModifier {
    @Binding var renaming: String?
    @Binding var deleting: String?
    @Binding var topics: [ChatTopic]
    /// The old name and the new one, or nothing when it is gone.
    let changed: (String, String?) -> Void
    @Environment(AppState.self) private var app
    @State private var fresh = ""
    @State private var problem: String?
    private var clean: String { fresh.replacingOccurrences(of: "#", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    func body(content: Content) -> some View {
        content
            .onChange(of: renaming) { _, name in if let name { fresh = name } }
            .alert("Thema umbenennen", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { name in
                TextField("Name", text: $fresh).accessibilityIdentifier("topic-rename")
                Button("Sichern") { let wanted = clean; if !wanted.isEmpty, wanted != name { rename(name, String(wanted.prefix(30))) } }
                Button("Abbrechen", role: .cancel) {}
            } message: { _ in Text("Gilt für euch beide. Gibt es den Namen schon, werden beide Themen zu einem.") }
            .alert(deleting.map { "„\($0)“ löschen?" } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { name in
                Button("Löschen", role: .destructive) { remove(name) }
                Button("Abbrechen", role: .cancel) {}
            } message: { name in let count = topics.first { $0.name == name }?.count ?? 0; Text((count == 1 ? "Die Nachricht bleibt" : "Alle \(count) Nachrichten bleiben") + " im Chat. Nur das Thema verschwindet, bei euch beiden.") }
            .alert("Das hat nicht geklappt", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK", role: .cancel) {} } message: { Text(problem ?? "") }
    }
    private func keep(_ list: [ChatTopic]) { let chosen = Set(topics.filter(\.chosen).map(\.name)); withAnimation(.smooth(duration: 0.25)) { topics = list.map { var topic = $0; topic.chosen = chosen.contains($0.name); return topic } } }
    private func rename(_ old: String, _ new: String) {
        Task {
            do { let answer = try await app.api.renameTopic(old, to: new), chosen = topics.contains { $0.name == old && $0.chosen }; keep(answer.topics); if chosen, let index = topics.firstIndex(where: { $0.name == answer.name }) { topics[index].chosen = true }; Haptics.success(); changed(old, answer.name) }
            catch { problem = error.localizedDescription }
        }
    }
    private func remove(_ name: String) { Task { do { keep(try await app.api.deleteTopic(name)); Haptics.success(); changed(name, nil) } catch { problem = error.localizedDescription } } }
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
    @State private var renaming: String?
    @State private var deleting: String?
    private var editable: Bool { app.features?.topicsEditable == true }
    private var name: String { fresh.replacingOccurrences(of: "#", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            List {
                Section { HStack { TextField("Neues Thema, z. B. Urlaub", text: $fresh).submitLabel(.done).onSubmit(add).accessibilityIdentifier("topic-new"); if !name.isEmpty { Button("Hinzufügen", action: add).disabled(name.count > 30) } } } footer: { Text(name.count > 30 ? "Höchstens 30 Zeichen." : "Themen gelten für euch beide. Im Chat ändert sich nichts, du findest alles unter „Geteilt › Themen“ und über die Suche.") }
                if !topics.isEmpty { Section { ForEach(topics) { topic in
                    Button { toggle(topic) } label: { HStack { Label(topic.name, systemImage: "tag.fill").foregroundStyle(Color.primary); Spacer(); Text("\(topic.count)").foregroundStyle(.secondary).monospacedDigit(); Image(systemName: topic.chosen ? "checkmark.circle.fill" : "circle").foregroundStyle(topic.chosen ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(.tertiary)) }.contentShape(Rectangle()) }.accessibilityAddTraits(topic.chosen ? .isSelected : [])
                        .swipeActions(edge: .trailing) { if editable { Button("Löschen", systemImage: "trash", role: .destructive) { deleting = topic.name }; Button("Umbenennen", systemImage: "pencil") { renaming = topic.name }.tint(LovePalette.violet) } }
                        .contextMenu { if editable { Button("Umbenennen", systemImage: "pencil") { renaming = topic.name }; Button("Löschen", systemImage: "trash", role: .destructive) { deleting = topic.name } } }
                } } header: { Text("Eure Themen") } footer: { if editable { Text("Zum Umbenennen oder Löschen ein Thema nach links wischen.") } } }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.orange) }
            }
            .navigationTitle("Themen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Sichern", systemImage: "checkmark") { save() }.disabled(busy).accessibilityIdentifier("topic-save") } }
            .modifier(TopicEditing(renaming: $renaming, deleting: $deleting, topics: $topics) { _, _ in })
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
    @State private var renaming: String?
    @State private var deleting: String?
    @State private var managing = false
    private var editable: Bool { app.features?.topicsEditable == true }
    private var partner: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if app.features?.tagsEnabled != true { ContentUnavailableView("Noch nicht verfügbar", systemImage: "server.rack", description: Text("Themen brauchen auf eurem Server die Version 13.0.1.")) }
            else if topics.isEmpty { if loading { ProgressView().frame(maxWidth: .infinity).padding(40) } else { ContentUnavailableView("Noch keine Themen", systemImage: "tag", description: Text("Halte im Chat eine Nachricht gedrückt und tippe auf „Thema“. Alles zum selben Thema findest du dann hier.")) } }
            else {
                ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(topics) { topic in Button { chosen = topic.name } label: { HStack(spacing: 6) { Text(topic.name); Text("\(topic.count)").monospacedDigit().opacity(0.7) }.font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9).foregroundStyle(chosen == topic.name ? .white : .primary).background(chosen == topic.name ? AnyShapeStyle(LovePalette.violet) : AnyShapeStyle(LoveSurface.card), in: Capsule()) }.buttonStyle(.lovePress).accessibilityAddTraits(chosen == topic.name ? .isSelected : []).contextMenu { if editable { Button("Umbenennen", systemImage: "pencil") { renaming = topic.name }; Button("Löschen", systemImage: "trash", role: .destructive) { deleting = topic.name } } } } }.padding(.horizontal, 18) }.scrollIndicators(.hidden).padding(.horizontal, -18)
                if let topic = topics.first(where: { $0.name == chosen }) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) { Text(topic.name).font(.headline).lineLimit(1); Text(topic.count == 1 ? "1 Nachricht" : "\(topic.count) Nachrichten").font(.footnote).foregroundStyle(.secondary).monospacedDigit() }
                        Spacer(minLength: 0)
                        if editable {
                            Button { renaming = topic.name } label: { Image(systemName: "pencil").font(.subheadline.weight(.semibold)).frame(width: 36, height: 36).contentShape(Circle()) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel("Thema umbenennen").accessibilityIdentifier("topic-edit")
                            Button { managing = true } label: { Text("Verwalten").font(.subheadline.weight(.semibold)).padding(.horizontal, 13).frame(height: 36).contentShape(Capsule()) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule()).accessibilityIdentifier("topic-manage")
                        }
                    }
                }
                LazyVStack(spacing: 0) { ForEach(found) { message in
                    Button { app.openOriginal("chat", message.id) } label: { ChatResultRow(message: message, name: partner) }.buttonStyle(.plain)
                    if message.id != found.last?.id { Divider().padding(.leading, 52) }
                } }.padding(.horizontal, 14).padding(.vertical, 4).background(LoveSurface.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                if more { Button("Mehr laden") { Task { await load(fresh: false) } }.buttonStyle(.glass).frame(maxWidth: .infinity).disabled(loading) }
            }
        }
        .modifier(TopicEditing(renaming: $renaming, deleting: $deleting, topics: $topics, changed: changed))
        .sheet(isPresented: $managing) { TopicManager(topics: $topics, changed: changed) }
        .task { topics = (try? await app.api.topics()) ?? []; if chosen == nil { chosen = topics.first?.name }; if topics.isEmpty { loading = false } }
        .task(id: chosen) { if chosen != nil { await load(fresh: true) } }
    }
    private func changed(_ old: String, _ new: String?) { if chosen == old || !topics.contains(where: { $0.name == chosen }) { found = []; chosen = new ?? topics.first?.name } else if new != nil { Task { await load(fresh: true) } } }
    private func load(fresh: Bool) async {
        guard let chosen else { return }
        loading = true; defer { loading = false }; if fresh { found = []; more = false }
        guard let page = try? await app.api.chat("/shared", ["kind": "tag", "tag": chosen, "offset": String(found.count)], as: ChatFindings.self), chosen == self.chosen, !Task.isCancelled else { return }
        found += page.messages; more = page.hasMore
    }
}

/// Every topic in one list: rename, join or delete.
private struct TopicManager: View {
    @Binding var topics: [ChatTopic]
    let changed: (String, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var renaming: String?
    @State private var deleting: String?
    var body: some View {
        NavigationStack {
            List {
                Section { ForEach(topics) { topic in
                    HStack(spacing: 12) {
                        Label(topic.name, systemImage: "tag.fill"); Spacer(minLength: 0)
                        Text("\(topic.count)").foregroundStyle(.secondary).monospacedDigit()
                        Menu { Button("Umbenennen", systemImage: "pencil") { renaming = topic.name }; Button("Löschen", systemImage: "trash", role: .destructive) { deleting = topic.name } } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 36, height: 36).contentShape(Rectangle()) }.accessibilityLabel("\(topic.name) bearbeiten")
                    }.swipeActions(edge: .trailing) { Button("Löschen", systemImage: "trash", role: .destructive) { deleting = topic.name }; Button("Umbenennen", systemImage: "pencil") { renaming = topic.name }.tint(LovePalette.violet) }
                } } footer: { Text("Themen gelten für euch beide. Löschen entfernt nur das Thema, die Nachrichten bleiben im Chat.") }
            }
            .overlay { if topics.isEmpty { ContentUnavailableView("Noch keine Themen", systemImage: "tag") } }
            .navigationTitle("Themen verwalten").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .modifier(TopicEditing(renaming: $renaming, deleting: $deleting, topics: $topics, changed: changed))
        }.presentationDetents([.medium, .large])
    }
}
