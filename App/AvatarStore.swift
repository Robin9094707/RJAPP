import CryptoKit
import SwiftUI

/// The profile pictures of the two. Each picture is loaded once and stays on this iPhone until the server names a new one.
@MainActor @Observable final class AvatarStore {
    static let shared = AvatarStore()
    private(set) var mine: UIImage?
    private(set) var partner: UIImage?
    /// A picture the other person would like to see here. It changes nothing until it is accepted.
    private(set) var suggestion: UIImage?
    private(set) var suggestionStamp: String?
    /// The own suggestion the other person has not answered yet.
    private(set) var waiting = false
    private(set) var busy = false
    @ObservationIgnored private var loading = Set<String>()
    private enum Slot: String, CaseIterable { case mine, partner, suggestion }
    private static let stampKey = "rjlove.avatar-stamps"
    private var stamps: [String: String] { get { UserDefaults.standard.dictionary(forKey: Self.stampKey) as? [String: String] ?? [:] } set { UserDefaults.standard.set(newValue, forKey: Self.stampKey) } }

    private init() {
        // From the disk at once, so nobody sees the letter first and then the picture.
        mine = Self.read(.mine); partner = Self.read(.partner)
    }
    /// The notification extension shows the same face; that is why the pictures lie in the shared folder.
    private static func file(_ slot: Slot) -> URL {
        let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.de.rj.love") ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent("avatar-\(slot.rawValue).jpg")
    }
    private static func read(_ slot: Slot) -> UIImage? { UIImage(contentsOfFile: file(slot).path)?.preparingForDisplay() }

    func adopt(me: UserProfile, partner other: PartnerSnapshot?, api: APIClient) {
        follow(.mine, id: me.id, stamp: me.avatar, path: "/v1/avatar/" + me.id, api: api)
        if let other { follow(.partner, id: other.id, stamp: other.avatar, path: "/v1/avatar/" + other.id, api: api) }
        follow(.suggestion, id: me.id, stamp: me.avatarSuggestion, path: "/v1/avatar/suggestion", api: api)
        let open = other?.avatarSuggestion != nil; if waiting != open { waiting = open }
    }
    private func follow(_ slot: Slot, id: String, stamp: String?, path: String, api: APIClient) {
        let wanted = stamp.map { id + ":" + $0 }
        guard let wanted else { if stamps[slot.rawValue] != nil { put(nil, slot, nil) }; return }
        if stamps[slot.rawValue] == wanted, image(slot) != nil { return }
        guard loading.insert(wanted).inserted else { return }
        Task {
            defer { loading.remove(wanted) }
            guard let data = try? await api.avatar(path), let image = await UIImage(data: data)?.byPreparingForDisplay() else { return }
            try? data.write(to: Self.file(slot), options: .atomic); put(image, slot, wanted)
        }
    }
    private func image(_ slot: Slot) -> UIImage? { switch slot { case .mine: mine; case .partner: partner; case .suggestion: suggestion } }
    private func put(_ image: UIImage?, _ slot: Slot, _ stamp: String?) {
        stamps[slot.rawValue] = stamp
        if image == nil { try? FileManager.default.removeItem(at: Self.file(slot)) }
        withAnimation(.easeInOut(duration: 0.25)) {
            switch slot {
            case .mine: mine = image
            case .partner: partner = image
            case .suggestion: suggestion = image; suggestionStamp = stamp?.components(separatedBy: ":").last
            }
        }
    }
    func signOut() { for slot in Slot.allCases { put(nil, slot, nil) }; waiting = false }

    // MARK: Changing

    /// 640 pixels are sharp even on the largest place in the app and stay well below 200 KB.
    nonisolated static func prepared(_ image: UIImage) -> Data? {
        let side: CGFloat = 640, format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let scale = max(side / image.size.width, side / image.size.height), size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            UIColor.white.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: side, height: side))
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }.jpegData(compressionQuality: 0.86)
    }
    func change(to image: UIImage?, app: AppState) async throws {
        busy = true; defer { busy = false }
        var data: Data?
        if let image { data = await Task.detached { Self.prepared(image) }.value; if data == nil { throw MediaError.unreadable } }
        let stamp = try await app.api.setAvatar(data)
        if let data, let id = app.me?.id, let stamp { try? data.write(to: Self.file(.mine), options: .atomic); put(UIImage(data: data), .mine, id + ":" + stamp) } else { put(nil, .mine, nil) }
        Haptics.success()
    }
    func suggest(_ image: UIImage?, app: AppState) async throws {
        busy = true; defer { busy = false }
        var data: Data?
        if let image { data = await Task.detached { Self.prepared(image) }.value; if data == nil { throw MediaError.unreadable } }
        try await app.api.suggestAvatar(data); waiting = data != nil; Haptics.success()
    }
    func answer(_ accept: Bool, app: AppState) async throws {
        guard let stamp = suggestionStamp else { return }
        busy = true; defer { busy = false }
        try await app.api.answerAvatar(accept, stamp: stamp)
        if accept, let picture = suggestion, let id = app.me?.id {
            try? FileManager.default.removeItem(at: Self.file(.mine)); try? FileManager.default.copyItem(at: Self.file(.suggestion), to: Self.file(.mine)); put(picture, .mine, id + ":" + stamp)
        }
        put(nil, .suggestion, nil); Haptics.success()
    }
    #if DEBUG
    func preview() {
        func face(_ colors: [UIColor], _ symbol: String) -> UIImage { UIGraphicsImageRenderer(size: CGSize(width: 400, height: 400)).image { context in
            let gradient = CGGradient(colorsSpace: nil, colors: colors.map(\.cgColor) as CFArray, locations: nil)!; context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 400, y: 400), options: [])
            UIImage(systemName: symbol)?.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(x: 110, y: 110, width: 180, height: 180)) } }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--faces") { partner = face([.systemTeal, .systemIndigo], "tortoise.fill"); mine = face([.systemOrange, .systemPink], "bird.fill") }
        if arguments.contains("--suggested") { suggestion = face([.systemGreen, .systemTeal], "leaf.fill"); suggestionStamp = "x" }
    }
    #endif
}

extension APIClient {
    func avatar(_ path: String) async throws -> Data {
        let (data, answer) = try await URLSession.shared.data(for: try request(path: path, method: "GET"))
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw MediaError.unreadable }
        return data
    }
    private struct AvatarAnswer: Decodable { var avatar: String? }
    private func body(_ image: Data?) throws -> Data { try JSONSerialization.data(withJSONObject: image.map { ["image_base64": $0.base64EncodedString()] } ?? [:]) }
    func setAvatar(_ image: Data?) async throws -> String? { try await execute(try request(path: "/v1/avatar", method: "POST", body: body(image)), as: AvatarAnswer.self).avatar }
    func suggestAvatar(_ image: Data?) async throws { _ = try await execute(try request(path: "/v1/avatar/suggest", method: "POST", body: body(image)), as: AvatarAnswer.self) }
    func answerAvatar(_ accept: Bool, stamp: String) async throws { _ = try await execute(try request(path: "/v1/avatar/suggestion", method: "POST", body: JSONSerialization.data(withJSONObject: ["accept": accept, "stamp": stamp])), as: AvatarAnswer.self) }
}
