import CryptoKit
import Foundation

/// What somebody lets the other one do with a device. The order counts: further right is more.
enum HomeMode: String, Codable, CaseIterable, Comparable, Sendable {
    case hidden, view, control
    private var rank: Int { switch self { case .hidden: 0; case .view: 1; case .control: 2 } }
    static func < (a: HomeMode, b: HomeMode) -> Bool { a.rank < b.rank }
}

/// What the server knows about both homes: fingerprints and permissions, never names.
struct HomeShareState: Codable, Equatable, Sendable {
    struct Device: Codable, Equatable, Identifiable, Sendable {
        let key: String, loose: String, kind: String, secure: Bool
        var mode: HomeMode
        /// Only on the way to the server: the fingerprint before it was renamed.
        var was: String? = nil
        var id: String { key }
    }
    struct Side: Codable, Equatable, Sendable {
        var ready = false, placeID: String? = nil, place: String? = nil, present = false, devices: [Device] = []
        enum CodingKeys: String, CodingKey { case ready, place, present, devices; case placeID = "place_id" }
    }
    struct Place: Codable, Equatable, Identifiable, Hashable, Sendable { let id: String, name: String; var home = false }
    var mine = Side(), theirs: Side? = nil, hidden: [String] = [], places: [Place] = [], suggested: String? = nil
}

/// HomeKit gives every iPhone its own number for the same device and no longer tells the serial number.
/// Name, room, maker and model belong to the shared home and read the same on both, so they make the fingerprint. Test: `HomeRulesSmoke`.
struct HomePrint: Equatable, Sendable {
    let key: String, loose: String, kind: String
    init(name: String, room: String, maker: String?, model: String?, category: String) {
        key = Self.hash(["device", name, room, maker ?? "", model ?? ""])
        // Maker or model can be missing for a moment on one of the two.
        loose = Self.hash(["place", name, room])
        kind = Self.hash(["kind", maker ?? "", model ?? "", category])
    }
    private static func hash(_ parts: [String]) -> String {
        let words = parts.map { $0.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return SHA256.hash(data: Data(words.joined(separator: "\u{1F}").utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}

enum HomeRules {
    struct Found: Equatable, Sendable { let uid: String, print: HomePrint, secure: Bool }

    /// The list of one's own devices for the server. `known` is which fingerprint a device had on this iPhone before.
    /// A doubt always ends with less: locks, gates and alarms start hidden, and nothing gets wider by being renamed or replaced.
    static func merge(found: [Found], saved: [HomeShareState.Device], known: [String: String]) -> [HomeShareState.Device] {
        // Apple Home is still loading: nothing may be taken away because of that.
        guard !found.isEmpty else { return saved }
        let old = Dictionary(saved.map { ($0.key, $0) }, uniquingKeysWith: { a, b in a.mode < b.mode ? a : b })
        let here = Set(found.map(\.print.key))
        var used = Set<String>(), result: [String: HomeShareState.Device] = [:], order: [String] = []
        func put(_ item: Found, _ mode: HomeMode, was: String? = nil) {
            let key = item.print.key
            if var there = result[key] {
                // Two that cannot be told apart: the stricter one counts for both.
                there.mode = min(there.mode, item.secure && !there.secure ? .hidden : mode)
                result[key] = .init(key: key, loose: there.loose, kind: there.kind, secure: there.secure || item.secure, mode: there.mode, was: there.was)
            } else { order.append(key); result[key] = .init(key: key, loose: item.print.loose, kind: item.print.kind, secure: item.secure, mode: mode, was: was) }
        }
        var fresh: [Found] = []
        for item in found {
            if let before = old[item.print.key] { put(item, item.secure && !before.secure ? .hidden : before.mode) }
            else if let key = known[item.uid], !here.contains(key), let before = old[key] { used.insert(key); put(item, item.secure && !before.secure ? .hidden : before.mode, was: key) }
            else { fresh.append(item) }
        }
        for item in fresh {
            let usual: HomeMode = item.secure ? .hidden : .control
            // Renamed while this iPhone had forgotten the device, or replaced by the same model: what was closed stays closed.
            let lost = saved.filter { $0.kind == item.print.kind && !here.contains($0.key) && !used.contains($0.key) }.min { $0.mode < $1.mode }
            if let lost, lost.mode < usual { used.insert(lost.key); put(item, lost.mode) } else { put(item, usual) }
        }
        // What is missing right now may come back tomorrow.
        return order.compactMap { result[$0] } + Array(saved.filter { !here.contains($0.key) && !used.contains($0.key) }.suffix(max(0, 400 - order.count)))
    }

    /// What the other one allows for this device. `nil` means: not known there, so it is not shown.
    /// `same` is how many devices in this home share the loose fingerprint.
    static func allowed(_ print: HomePrint, by devices: [HomeShareState.Device], same: Int) -> HomeMode? {
        if let exact = devices.first(where: { $0.key == print.key }) { return exact.mode }
        let near = devices.filter { $0.loose == print.loose }
        return near.count == 1 && same == 1 ? near[0].mode : nil
    }

    /// Which of these homes is the one that `devices` describe? The names prove nothing, many are called "Zuhause".
    static func match(_ homes: [(id: String, prints: [HomePrint])], devices: [HomeShareState.Device]) -> String? {
        let keys = Set(devices.map(\.key)), loose = Set(devices.map(\.loose))
        let scores = homes.map { home in (home.id, home.prints.reduce(0) { $0 + (keys.contains($1.key) ? 2 : loose.contains($1.loose) ? 1 : 0) }) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        guard let best = scores.first, scores.count < 2 || scores[1].1 < best.1 else { return nil }
        return best.0
    }
}
