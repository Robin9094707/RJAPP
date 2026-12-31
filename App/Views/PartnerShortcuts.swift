import SwiftUI

/// Things that are waiting for you right now. Always visible, independent of auto-presentation
/// settings, so nothing gets stuck unseen (photo wishes, unheard walkie messages).
struct AttentionBanners: View {
    @Environment(AppState.self) private var app
    @State private var walkie = WalkieService.shared
    private var partnerName: String { app.partner?.displayName ?? "Dein Lieblingsmensch" }
    var body: some View {
        VStack(spacing: 10) {
            if let request = app.incomingPhotoRequests.first {
                banner(symbol: "camera.fill", tint: LovePalette.blue,
                       title: "\(partnerName) wünscht sich ein Foto",
                       detail: request.payload.title?.isEmpty == false ? request.payload.title! : "Bitte lächeln 🥰",
                       action: "Lächeln") {
                    UserDefaults.standard.removeObject(forKey: "rjlove.photo-skip." + request.id)
                    app.pendingPhotoRequest = request
                }
                .accessibilityIdentifier("home-photo-request")
            }
            if !walkie.unheard.isEmpty {
                NavigationLink { WalkieView() } label: {
                    bannerLabel(symbol: "antenna.radiowaves.left.and.right", tint: LovePalette.coral,
                                title: walkie.unheard.count == 1 ? "Neuer Funk von \(partnerName)" : "\(walkie.unheard.count) neue Funknachrichten",
                                detail: app.myStatus?.isQuiet == true ? "Ruhemodus · zum Anhören tippen" : "Zum Anhören tippen", action: "Hören")
                }
                .buttonStyle(.lovePress)
            }
        }
    }
    private func banner(symbol: String, tint: Color, title: String, detail: String, action: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { bannerLabel(symbol: symbol, tint: tint, title: title, detail: detail, action: action) }
            .buttonStyle(.lovePress)
    }
    private func bannerLabel(symbol: String, tint: Color, title: String, detail: String, action: String) -> some View {
        HStack(spacing: 12) {
            LoveIcon(symbol: symbol, tint: tint, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(action).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(tint.gradient, in: Capsule())
        }
        .padding(14)
        .loveGlass(in: RoundedRectangle(cornerRadius: LoveMetrics.tileRadius, style: .continuous), tint: tint.opacity(0.06))
    }
}

/// The shortcuts both have always chosen for themselves. They live on the page of the other person.
struct PartnerShortcuts: View {
    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editing = false
    private var items: [HomeShortcut] { app.homeLayout.chosen }
    var body: some View {
        LoveGroup("Deine Schnellzugriffe") {
            if !items.isEmpty {
                EvenGrid(items: items, columns: typeSize.isAccessibilitySize ? 2 : 4, spacing: 6, rowSpacing: 16) { item in
                    Button { app.open(item.action) } label: {
                        VStack(spacing: 7) { LoveIcon(symbol: item.action.symbol, tint: item.action.tint, size: 50); Text(item.title).font(.caption.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85) }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.lovePress).accessibilityIdentifier("shortcut-" + item.action.rawValue)
                }.padding(.vertical, 4)
                Divider()
            }
            Button { editing = true } label: { Label(items.isEmpty ? "Schnellzugriffe auswählen" : "Anpassen", systemImage: "slider.horizontal.3").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(LovePalette.pink).accessibilityIdentifier("shortcuts-edit")
        }.sheet(isPresented: $editing) { ShortcutEditor() }
    }
}
extension HomeLayout {
    /// Both lists of the former overview in one, without what every page offers anyway.
    var chosen: [HomeShortcut] {
        var seen = Set<HomeQuickAction>()
        return (shortcuts + actions).filter { ![.home, .messenger, .partner].contains($0.action) && seen.insert($0.action).inserted }
    }
    /// The server keeps two lists of twelve; the older parts of the layout stay as they were.
    mutating func choose(_ list: [HomeShortcut]) { shortcuts = Array(list.prefix(12)); actions = Array(list.dropFirst(12).prefix(12)) }
}
extension HomeQuickAction {
    /// What can be offered as a button. The old overview is gone; saved buttons for it lead into the chat.
    static let offered = allCases.filter { ![.home, .messenger, .partner].contains($0) }
}
struct ShortcutEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var items: [HomeShortcut] = []
    @State private var saving = false
    @State private var error: String?
    private var wrong: Bool { items.contains { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.title.count > 24 } }
    private var free: [HomeQuickAction] { HomeQuickAction.offered.filter { action in !items.contains { $0.action == action } } }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(items) { item in
                        HStack(spacing: 14) { LoveIcon(symbol: item.action.symbol, tint: item.action.tint, size: 30); TextField(item.action.title, text: $items.element(item).title).accessibilityIdentifier("shortcut-title-" + item.id) }
                    }.onMove { items.move(fromOffsets: $0, toOffset: $1) }.onDelete { items.remove(atOffsets: $0) }
                } footer: { Text("Namen antippen zum Ändern, rechts am Griff verschieben. Jeder von euch hat seine eigene Auswahl.") }
                if items.count < 24, !free.isEmpty {
                    Section("Hinzufügen") { ForEach(free) { action in Button { withAnimation { items.append(HomeShortcut(action: action)) } } label: { Label { Text(action.full).foregroundStyle(Color.primary) } icon: { Image(systemName: "plus.circle.fill").foregroundStyle(.green) } }.accessibilityIdentifier("shortcut-add-" + action.rawValue) } }
                }
                if let error { Section { Text(error).foregroundStyle(.orange) } }
            }
            .environment(\.editMode, .constant(.active)).disabled(saving).lovePage()
            .navigationTitle("Schnellzugriffe").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) { Button("Speichern", role: .confirm) { Task { await save() } }.disabled(saving || wrong).accessibilityIdentifier("shortcuts-save") }
            }.interactiveDismissDisabled(saving).onAppear { items = app.homeLayout.chosen }
        }
    }
    private func save() async {
        saving = true; defer { saving = false }
        var layout = app.homeLayout; layout.choose(items)
        do {
            do { app.applyPreferences(try await app.api.savePreferences(layout, revision: app.homeRevision)) }
            catch APIClientError.server(status: 409, message: _) {
                // Changed on another device in between: take its state and set only the shortcuts.
                let newest = try await app.api.preferences(); layout = newest.dashboard; layout.choose(items)
                app.applyPreferences(try await app.api.savePreferences(layout, revision: newest.revision))
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
extension APIClient {
    func preferences() async throws -> UserPreferences {
        try await execute(try request(path: "/v1/preferences", method: "GET"), as: UserPreferences.self)
    }
    func savePreferences(_ layout: HomeLayout, revision: Int) async throws -> UserPreferences {
        try await execute(try request(path: "/v1/preferences", method: "POST", body: encoder.encode(UserPreferences(dashboard: layout, revision: revision))), as: UserPreferences.self)
    }
}
