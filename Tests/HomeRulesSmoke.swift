// swiftc App/Home/HomeRules.swift Tests/HomeRulesSmoke.swift -parse-as-library -o /tmp/rj-home-smoke && /tmp/rj-home-smoke
import Foundation

@main enum HomeRulesSmoke {
    static func print(_ name: String, _ room: String = "Flur", _ model: String? = "A1", _ category: String = "lamp") -> HomePrint { HomePrint(name: name, room: room, maker: "Haus", model: model, category: category) }
    static func found(_ uid: String, _ print: HomePrint, secure: Bool = false) -> HomeRules.Found { .init(uid: uid, print: print, secure: secure) }
    static func main() {
        let lamp = print("Lampe"), other = print("Lampe", "Küche"), lock = print("Haustür", "Flur", "L1", "lock")
        // Both iPhones come to the same result, however the letters are stored.
        precondition(print("Tür ") == print("Tu\u{308}r") && lamp == print("LAMPE") && lamp != other && lamp.kind == other.kind)
        precondition(lamp.key.count == 32 && lamp.key != lamp.loose)

        // The first time: lamps may be used, locks are closed.
        var list = HomeRules.merge(found: [found("1", lamp), found("2", lock, secure: true)], saved: [], known: [:])
        precondition(list.map(\.mode) == [.control, .hidden])
        list[0].mode = .hidden; list[1].mode = .control
        precondition(HomeRules.merge(found: [found("1", lamp), found("2", lock, secure: true)], saved: list, known: [:]).map(\.mode) == [.hidden, .control])
        precondition(HomeRules.merge(found: [], saved: list, known: [:]) == list)

        // Renamed: this iPhone knows the device. After a new installation at least nothing gets wider.
        let named = print("Stehlampe"), moved = HomeRules.merge(found: [found("1", named), found("2", lock, secure: true)], saved: list, known: ["1": lamp.key])
        precondition(moved.count == 2 && moved[0].mode == .hidden && moved[0].was == lamp.key)
        let blind = HomeRules.merge(found: [found("9", named), found("8", print("Tor", "Flur", "L1", "lock"), secure: true)], saved: list, known: [:])
        precondition(blind[0].mode == .hidden && blind[1].mode == .hidden)
        let key = HomeRules.merge(found: [found("2", print("Wohnungstür", "Flur", "L1", "lock"), secure: true)], saved: list, known: ["2": lock.key])
        precondition(key[0].mode == .control && key[0].was == lock.key)
        // A lamp that turns out to be a lock has never been allowed.
        precondition(HomeRules.merge(found: [found("1", lamp, secure: true)], saved: [.init(key: lamp.key, loose: lamp.loose, kind: lamp.kind, secure: false, mode: .control)], known: [:])[0].mode == .hidden)
        // Two with the same name and room: the stricter one counts. One that is away for a day keeps its rule.
        precondition(HomeRules.merge(found: [found("1", lamp), found("3", lamp, secure: true)], saved: [], known: [:]).map(\.mode) == [.hidden])
        precondition(HomeRules.merge(found: [found("2", lock, secure: true)], saved: list, known: [:]).first { $0.key == lamp.key }?.mode == .hidden)

        // The other side: unknown means closed, a missing model is forgiven only when there is no doubt.
        precondition(HomeRules.allowed(lamp, by: list, same: 1) == .hidden && HomeRules.allowed(other, by: list, same: 1) == nil)
        let vague = print("Haustür", "Flur", nil, "lock")
        precondition(HomeRules.allowed(vague, by: list, same: 1) == .control && HomeRules.allowed(vague, by: list, same: 2) == nil)

        // Two homes with the same name are told apart by what is in them.
        let homes = [(id: "a", prints: [other]), (id: "b", prints: [lamp, lock])]
        precondition(HomeRules.match(homes, devices: list) == "b" && HomeRules.match(homes, devices: []) == nil)
        precondition(HomeRules.match([(id: "a", prints: [lamp]), (id: "b", prints: [lamp])], devices: list) == nil)
        precondition(HomeMode.hidden < .view && HomeMode.view < .control)

        let answer = #"{"mine":{"ready":true,"place_id":"p","place":"Nest","present":true,"devices":[]},"theirs":null,"hidden":[],"places":[{"id":"p","name":"Nest","home":true}],"suggested":null}"#
        let state = try! JSONDecoder().decode(HomeShareState.self, from: Data(answer.utf8)); precondition(state.mine.placeID == "p" && state.mine.present && state.theirs == nil)
        Swift.print("HomeRules ok")
    }
}
