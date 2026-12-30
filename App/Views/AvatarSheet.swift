import PhotosUI
import SwiftUI

/// The own profile picture, or a suggestion for the other person.
struct AvatarSheet: View {
    var suggesting = false
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var store = AvatarStore.shared
    @State private var picking = false
    @State private var cropping: ChatDocument?
    @State private var failure: String?
    private var partner: String { app.partner?.displayName ?? "Schatzi" }
    private var possible: Bool { app.features?.avatarEnabled == true }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    PartnerAvatar(name: suggesting ? partner : app.me?.displayName ?? "Du", size: 190, mine: !suggesting).overlay { if store.busy { ProgressView().tint(.white).controlSize(.large).padding(24).background(.black.opacity(0.35), in: Circle()) } }.padding(.top, 12)
                    Text(suggesting ? "Schlag \(partner) ein Profilbild vor. Es ändert sich erst, wenn \(partner) es annimmt." : "\(partner) sieht dein Profilbild im Chat, bei Mitteilungen und überall in RJ Love.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if possible {
                        Button { picking = true } label: { Label(suggesting ? "Bild aussuchen" : store.mine == nil ? "Bild auswählen" : "Anderes Bild auswählen", systemImage: "photo.on.rectangle.angled").font(.headline).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).controlSize(.large).tint(LovePalette.pink).disabled(store.busy).accessibilityIdentifier("avatar-pick")
                        if suggesting, store.waiting {
                            VStack(spacing: 10) { Label("Dein Vorschlag wartet auf \(partner).", systemImage: "hourglass").font(.subheadline.weight(.medium)); Button("Vorschlag zurücknehmen", role: .destructive) { act { try await store.suggest(nil, app: app) } }.font(.subheadline) }.frame(maxWidth: .infinity).loveCard()
                        }
                        if !suggesting { AvatarSuggestionCard(); if store.mine != nil { Button("Bild entfernen", role: .destructive) { act { try await store.change(to: nil, app: app) } }.disabled(store.busy) } }
                    } else { Label("Profilbilder brauchen auf eurem Server die Version 13.0.1.", systemImage: "server.rack").font(.subheadline).frame(maxWidth: .infinity).loveCard() }
                    if let failure { Text(failure).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center) }
                }.padding(22)
            }
            .background(LoveBackground()).navigationTitle(suggesting ? "Profilbild vorschlagen" : "Mein Profilbild").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", systemImage: "checkmark") { dismiss() } } }
            .sheet(isPresented: $picking) { ChatPhotoPicker(limit: 1, still: true) { results in picking = false; if let result = results.first { load(result) } }.ignoresSafeArea() }
            .fullScreenCover(item: $cropping) { item in CropView(file: item.url, round: true, action: suggesting ? "Vorschlagen" : "Übernehmen") { use(item.url, $0) } }
        }.presentationDetents([.large])
    }
    private func load(_ result: PHPickerResult) { Task { if let file = await ChatPhotoPicker.copy(result.itemProvider, .image) { cropping = ChatDocument(url: file) } else { failure = "Dieses Bild lässt sich nicht laden." } } }
    private func use(_ file: URL, _ choice: CropChoice) {
        act {
            guard let image = await Task.detached(operation: { ImageCropper.cut(file, choice) }).value else { throw MediaError.unreadable }
            if suggesting { try await store.suggest(image, app: app) } else { try await store.change(to: image, app: app) }
            try? FileManager.default.removeItem(at: file)
        }
    }
    private func act(_ work: @escaping () async throws -> Void) { failure = nil; Task { do { try await work() } catch { failure = error.localizedDescription } } }
}

/// "… schlägt dir ein Profilbild vor": one tap accepts it.
struct AvatarSuggestionCard: View {
    var compact = false
    @Environment(AppState.self) private var app
    @State private var store = AvatarStore.shared
    private var partner: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        if let image = store.suggestion {
            Group {
                if compact {
                    HStack(spacing: 11) { picture(image, 44); Text("\(partner) schlägt dir ein Profilbild vor").font(.footnote.weight(.medium)).lineLimit(2).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0); round("xmark", "Lieber nicht", false); round("checkmark", "Profilbild übernehmen", true) }
                        .padding(8).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30, style: .continuous)).padding(.horizontal, 20)
                } else {
                    VStack(spacing: 14) {
                        Text("Vorschlag von \(partner)").font(.headline); picture(image, 130)
                        HStack(spacing: 12) { Button("Lieber nicht") { answer(false) }.buttonStyle(.glass); Button("Übernehmen", systemImage: "checkmark") { answer(true) }.buttonStyle(.glassProminent).tint(LovePalette.pink) }.controlSize(.large)
                    }.frame(maxWidth: .infinity).loveCard()
                }
            }.disabled(store.busy).transition(.opacity).accessibilityIdentifier("avatar-suggestion")
        }
    }
    private func picture(_ image: UIImage, _ size: CGFloat) -> some View { Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle()).accessibilityLabel("Vorgeschlagenes Profilbild") }
    private func round(_ symbol: String, _ title: String, _ accept: Bool) -> some View {
        Button { answer(accept) } label: { Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(accept ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary)).frame(width: 38, height: 38).background(accept ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(.quaternary), in: Circle()).contentShape(Circle()) }.buttonStyle(.plain).accessibilityLabel(title)
    }
    private func answer(_ accept: Bool) { Task { do { try await store.answer(accept, app: app) } catch { app.alert = AppAlert(title: "Profilbild", message: error.localizedDescription); await app.syncNow(showErrors: false) } } }
}
