import SwiftUI

/// Right from the plus: look at the wish, change it a little, send it. Nothing goes out before the button is pressed.
struct PhotoWishSheet: View {
    var done: () -> Void = {}
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rjlove.photo-wish-draft") private var draft = ""
    @State private var title = ""
    @State private var nudged = false
    @State private var tall: CGFloat = 420
    @FocusState private var writing: Bool
    static let usual = "Bitte lächeln, nur für mich 💗"
    private static let ideas = [usual, "Was machst du gerade? 👀", "Zeig mir deine Aussicht 🌤️", "Dein Outfit heute 😍", "Grimasse, sofort 🤪", "Gute-Nacht-Gesicht 🌙", "Was isst du? 🍝"]
    private var partner: String { app.partner?.displayName ?? "Schatzi" }
    private var words: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "camera.fill").font(.title3.weight(.semibold)).foregroundStyle(.white).frame(width: 46, height: 46).background(LovePalette.pink.gradient, in: Circle())
                    VStack(alignment: .leading, spacing: 1) { Text("Fotowunsch").font(.title3.weight(.bold)); Text("an \(partner)").font(.subheadline).foregroundStyle(.secondary) }
                    Spacer(minLength: 0)
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.subheadline.weight(.bold)).foregroundStyle(.secondary).frame(width: 34, height: 34).background(.quaternary.opacity(0.6), in: Circle()) }.buttonStyle(.lovePress).accessibilityLabel("Schließen")
                }
                TextField("Was möchtest du sehen?", text: $title, axis: .vertical).lineLimit(1...4).font(.title3.weight(.medium)).focused($writing)
                    .padding(.horizontal, 17).padding(.vertical, 14).background(LoveSurface.inset, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .onChange(of: title) { _, new in if new.count > 160 { title = String(new.prefix(160)) } }.accessibilityIdentifier("photo-wish-text")
                ScrollView(.horizontal) {
                    HStack(spacing: 8) { ForEach(Self.ideas, id: \.self) { idea in
                        Button { Haptics.selection(); withAnimation(.smooth(duration: 0.2)) { title = idea } } label: { Text(idea).font(.subheadline.weight(.medium)).foregroundStyle(words == idea ? .white : .primary).padding(.horizontal, 14).padding(.vertical, 9).background(words == idea ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(LoveSurface.inset), in: Capsule()) }.buttonStyle(.lovePress)
                    } }
                }.scrollIndicators(.hidden).scrollClipDisabled()
                if let open = app.outgoingPhotoRequest {
                    HStack(spacing: 10) {
                        Image(systemName: "hourglass").foregroundStyle(LovePalette.violet)
                        VStack(alignment: .leading, spacing: 1) { Text("„\(open.payload.title ?? "Bitte lächeln")“ wartet noch").font(.subheadline.weight(.semibold)).lineLimit(2); Text("Ein neuer Wunsch ersetzt ihn.").font(.caption).foregroundStyle(.secondary) }
                        Spacer(minLength: 6)
                        Button(nudged ? "Erinnert" : "Erinnern") { Task { nudged = await app.nudgePhotoRequest(open) } }.font(.subheadline.weight(.semibold)).buttonStyle(.glass).disabled(nudged || app.nudgingPhotoRequest)
                    }.padding(13).background(LovePalette.violet.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                Button { send() } label: { Label("Wünschen", systemImage: "arrow.up").font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 54).background(LovePalette.pink.gradient, in: Capsule()).contentShape(Capsule()) }
                    .buttonStyle(.lovePress).disabled(words.isEmpty).opacity(words.isEmpty ? 0.45 : 1).accessibilityIdentifier("photo-wish-send")
                Text("Die Kamera öffnet sich, sobald \(partner) RJ Love offen hat. Nach 12 Stunden verfällt der Wunsch von selbst.").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(22).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize).presentationDetents([.height(tall + 8)]).presentationDragIndicator(.hidden)
        .onAppear { title = draft.isEmpty ? Self.usual : draft }
    }
    private func send() {
        let wish = words; guard !wish.isEmpty else { return }
        Haptics.impact(.medium); dismiss(); done(); app.wishPhoto(wish)
    }
}
