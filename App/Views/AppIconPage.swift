import SwiftUI

/// The pictures for the Home Screen. iOS only takes what comes with the app; they are drawn by `Scripts/draw_app_icons.swift`.
struct AppIcon: Identifiable, Hashable {
    let id: String, title: String
    /// Empty: the usual picture.
    var asset: String? { id.isEmpty ? nil : "Icon-" + id }
    var preview: String { "IconPreview-" + (id.isEmpty ? "Default" : id) }
    static let key = "rjlove.app-icon"
    static let standard = AppIcon(id: "", title: "Unser Bild")
    static let groups: [(title: String, icons: [AppIcon])] = [
        ("Liebe", [standard, .init(id: "Heart", title: "Herz"), .init(id: "Pair", title: "Zwei Herzen"), .init(id: "Letter", title: "Liebesbrief")]),
        ("Nachrichten", [.init(id: "Premium", title: "iMessage Premium"), .init(id: "Talk", title: "Gespräch")]),
        ("Glas", [.init(id: "GlassHeart", title: "Glasherz"), .init(id: "GlassRings", title: "Ringe"), .init(id: "SoapBubble", title: "Seifenblase")]),
        ("Dunkel", [.init(id: "Neon", title: "Neon"), .init(id: "RoseGold", title: "Roségold"), .init(id: "Constellation", title: "Sternbild")]),
        ("Jahreszeiten", [.init(id: "Spring", title: "Frühling"), .init(id: "Summer", title: "Sommer"), .init(id: "Autumn", title: "Herbst"), .init(id: "Winter", title: "Winter")]),
        ("Verspielt", [.init(id: "Cloud", title: "Wolke"), .init(id: "Pixel", title: "Pixel")])
    ]
    static let all = groups.flatMap(\.icons)
    @MainActor static var current: AppIcon { let name = UIApplication.shared.alternateIconName; return all.first { $0.asset == name } ?? standard }
    /// After the backup came back: only when it is another one, because iOS tells about every change.
    @MainActor static func restore() {
        guard let wanted = UserDefaults.standard.string(forKey: key), let icon = all.first(where: { $0.id == wanted }), icon != current, UIApplication.shared.supportsAlternateIcons, UIApplication.shared.applicationState == .active else { return }
        UIApplication.shared.setAlternateIconName(icon.asset) { _ in }
    }
}

struct AppIconPage: View {
    @Environment(AppState.self) private var app
    @State private var chosen = AppIcon.current
    @State private var problem: String?
    @State private var guide = false
    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                VStack(spacing: 14) {
                    picture(chosen, 168).shadow(color: .black.opacity(0.22), radius: 22, y: 12).id(chosen.id).transition(.scale(scale: 0.86).combined(with: .opacity))
                    Text(chosen.title).font(.title2.weight(.bold)).contentTransition(.opacity)
                }.padding(.top, 14).frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel("Gewählt: \(chosen.title)")
                ForEach(AppIcon.groups, id: \.title) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(group.title).font(.headline).padding(.horizontal, 6).accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4), spacing: 14) { ForEach(group.icons) { tile($0) } }.loveCard()
                    }
                }
                if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                VStack(alignment: .leading, spacing: 8) {
                    Button { guide = true } label: { SettingsLine(title: "Eigenes Bild und eigener Name", symbol: "square.stack.3d.up.fill", tint: LovePalette.violet).loveCard() }.buttonStyle(.plain).accessibilityIdentifier("icon-guide")
                    Text("Gilt nur für dieses iPhone. Hell, dunkel oder getönt stellst du wie gewohnt auf dem Home-Bildschirm ein.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 6)
                }
            }.padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("App-Symbol").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $guide) { IconGuide() }
    }
    private func picture(_ icon: AppIcon, _ size: CGFloat) -> some View {
        Image(icon.preview).resizable().frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)).overlay { RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
    }
    private func tile(_ icon: AppIcon) -> some View {
        let on = icon == chosen
        return Button { choose(icon) } label: {
            VStack(spacing: 7) {
                picture(icon, 60).padding(4).overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LovePalette.pink, lineWidth: on ? 2.5 : 0) }
                Text(icon.title).font(.caption2.weight(on ? .semibold : .regular)).foregroundStyle(on ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(.secondary)).multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(icon.title).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("icon-" + icon.preview)
    }
    private func choose(_ icon: AppIcon) {
        guard icon != chosen else { return }
        guard UIApplication.shared.supportsAlternateIcons else { problem = "Dieses Gerät kann das App-Symbol nicht wechseln."; return }
        let before = chosen; Haptics.selection(); problem = nil
        withAnimation(.spring(duration: 0.35)) { chosen = icon }
        Task {
            do { try await UIApplication.shared.setAlternateIconName(icon.asset); UserDefaults.standard.set(icon.id, forKey: AppIcon.key); await SettingsBackup.shared.sync(app: app) }
            catch { withAnimation { chosen = before }; problem = "Das Symbol ließ sich gerade nicht wechseln. Versuch es noch einmal." }
        }
    }
}

/// The honest way to a picture and a name of one's own.
private struct IconGuide: View {
    @Environment(\.dismiss) private var dismiss
    private let steps = ["Öffne Apples App „Kurzbefehle“ und tippe auf das Plus.", "Wähle die Aktion „App öffnen“ und darin RJ Love.", "Tippe oben auf den Namen und dann auf „Zum Home-Bildschirm“.", "Tippe auf das Symbol, nimm dein eigenes Foto und schreib deinen Namen dazu.", "Tippe auf „Hinzufügen“."]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("iOS erlaubt Apps nur mitgelieferte Symbole und keinen anderen Namen. Mit Kurzbefehle geht es trotzdem:").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in HStack(alignment: .firstTextBaseline, spacing: 13) { Text("\(index + 1)").font(.subheadline.weight(.bold)).foregroundStyle(.white).frame(width: 26, height: 26).background(LovePalette.violet, in: Circle()); Text(step).fixedSize(horizontal: false, vertical: true) } }
                    }.loveCard()
                    Label("Das ist nur eine Verknüpfung. Die Zahl für ungelesene Nachrichten erscheint dort nicht, nur am echten Symbol. Behalte RJ Love deshalb in der App-Mediathek.", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                    if let url = URL(string: "shortcuts://create-shortcut") { Button { UIApplication.shared.open(url) } label: { Text("Kurzbefehle öffnen").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5) }.buttonStyle(.glassProminent).tint(LovePalette.violet).controlSize(.large) }
                }.padding(20)
            }.background(LoveBackground()).navigationTitle("Eigenes Bild und Name").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
    }
}
