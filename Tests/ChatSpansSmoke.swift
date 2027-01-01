import Foundation

@main @MainActor enum ChatSpansSmoke {
    static func main() throws {
        func bold(_ at: Int, _ count: Int) -> TextSpan { TextSpan(at: at, count: count, look: TextLook(weight: "bold")) }
        func red(_ at: Int, _ count: Int) -> TextSpan { TextSpan(at: at, count: count, look: TextLook(color: "#ff0000")) }
        // Selecting: only the chosen letters change, other looks stay.
        var spans = ChatSpans.change([], in: 2..<6, length: 10) { $0.weight = "bold" }
        precondition(spans == [bold(2, 4)])
        spans = ChatSpans.change(spans, in: 4..<8, length: 10) { $0.color = "#ff0000" }
        precondition(spans == [bold(2, 2), TextSpan(at: 4, count: 2, look: TextLook(weight: "bold", color: "#ff0000")), red(6, 2)])
        spans = ChatSpans.change(spans, in: 0..<10, length: 10) { $0.color = nil }
        precondition(spans == [bold(2, 4)])
        precondition(ChatSpans.change(spans, in: 0..<99, length: 10) { $0 = TextLook() } == [])
        // Typing before, inside, after and at the edges.
        let old = "Hallo Welt du", look = [bold(6, 4)]
        precondition(ChatSpans.follow(look, from: old, to: "Ja Hallo Welt du") == [bold(9, 4)])
        precondition(ChatSpans.follow(look, from: old, to: "Hallo Weeelt du", caret: 10) == [bold(6, 6)])
        precondition(ChatSpans.follow(look, from: old, to: "Hallo Welt du da") == look)
        precondition(ChatSpans.follow(look, from: old, to: "Hallo Weltx du", caret: 11) == look)
        precondition(ChatSpans.follow(look, from: old, to: "Hallo xWelt du", caret: 7) == [bold(7, 4)])
        precondition(ChatSpans.follow(look, from: old, to: "Hallo Erde du") == look)          // another word in its place
        precondition(ChatSpans.follow(look, from: old, to: "Hallo  du", caret: 6) == [])
        precondition(ChatSpans.follow(look, from: old, to: "Halt du") == [bold(3, 1)])
        precondition(ChatSpans.follow(look, from: old, to: "Hallo Wedu") == [bold(6, 2)])
        precondition(ChatSpans.follow(look, from: old, to: "") == [])
        precondition(ChatSpans.follow([bold(1, 1)], from: "aaa", to: "aaaa", caret: 1) == [bold(2, 1)])
        // Whatever happens, no look ever leaves the text.
        var random = SystemRandomNumberGenerator()
        for _ in 0..<4000 {
            func words() -> String { String((0..<Int.random(in: 0..<9, using: &random)).map { _ in "ab 😀é".randomElement(using: &random)! }) }
            let before = words(), after = words(), length = before.utf16.count
            guard length > 0 else { continue }
            let at = Int.random(in: 0..<length, using: &random), start = ChatSpans.tidy([bold(at, 3), red(0, at)], length: length)
            let next = ChatSpans.follow(start, from: before, to: after, caret: Bool.random(using: &random) ? Int.random(in: 0...after.utf16.count, using: &random) : nil)
            var place = 0
            for span in next { precondition(span.at >= place && span.count > 0); place = span.end }
            precondition(place <= after.utf16.count)
        }
        // Numbers from elsewhere never crash.
        precondition(ChatSpans.tidy([bold(-3, 5), bold(2, .max), bold(.max, .max)], length: 6) == [bold(2, 4)])
        // Blanks around a message.
        precondition(ChatSpans.trimmed("  Hallo du \n", [bold(0, 4), red(8, 4)]) == ("Hallo du", [bold(0, 2), red(6, 2)]))
        precondition(ChatSpans.trimmed("   ", [bold(0, 2)]) == ("", []))
        // Hidden words are given away nowhere.
        precondition(ChatSpans.covered("Ich 💗 dich sehr", [TextSpan(at: 7, count: 4, look: TextLook(cover: "tap"))]) == "Ich 💗 ▒▒▒ sehr")
        precondition(ChatSpans.covered("geheim", [TextSpan(at: 0, count: 3, look: TextLook(cover: "tap")), TextSpan(at: 3, count: 3, look: TextLook(color: "#ff0000", cover: "wipe"))]) == "▒▒▒")
        precondition(ChatSpans.covered("offen", [bold(0, 3)]) == "offen")
        // The way to the server and back, and looks from a newer app.
        let wire = try JSONEncoder().encode([TextSpan(at: 1, count: 2, look: TextLook(weight: "bold", italic: true, effect: "wave"))])
        let back = try JSONDecoder().decode([TextSpan].self, from: wire)
        precondition(back == [TextSpan(at: 1, count: 2, look: TextLook(weight: "bold", italic: true, effect: "wave"))])
        let newer = try JSONDecoder().decode([TextSpan].self, from: Data(#"[{"at":0,"count":2,"effect":"fromTheFuture","more":5}]"#.utf8))
        precondition(newer[0].look.effect == "fromTheFuture")

        // The draft: dictating, sending and dictating again.
        let store = UserDefaults(suiteName: "rj-draft-smoke")!; store.removePersistentDomain(forName: "rj-draft-smoke")
        let draft = DraftText(key: "d", store: store)
        draft.append("Hallo, wie geht's dir?"); precondition(draft.text == "Hallo, wie geht's dir?")
        draft.typed(draft.text + " Getippt"); draft.append(" Und wieder gesprochen. "); precondition(draft.text == "Hallo, wie geht's dir? Getippt Und wieder gesprochen.")
        draft.clear(); precondition(draft.text.isEmpty)
        draft.append("Test 1, 2, 3"); precondition(draft.text == "Test 1, 2, 3")            // nothing old comes back
        draft.typed("Test 1, 2, 3\n"); draft.append("neue Zeile"); precondition(draft.text == "Test 1, 2, 3\nneue Zeile")
        draft.selection = 0..<4; draft.change { $0.weight = "bold" }; draft.append("mehr")
        precondition(draft.spans == [bold(0, 4)] && DraftText(key: "d", store: store).spans == [bold(0, 4)])
        draft.set(String(repeating: "a", count: 3998)); precondition(!draft.append("bcd") && draft.text.count == 4000)
        draft.set(String(repeating: "a", count: 4100)); precondition(!draft.append("b") && draft.text.count == 4100)  // what is there is never cut
        store.removePersistentDomain(forName: "rj-draft-smoke")
        print("ChatSpans ok")
    }
}
