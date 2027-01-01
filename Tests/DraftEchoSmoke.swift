import Foundation

@main enum DraftEchoSmoke {
    static func main() {
        var echo = DraftEcho()
        func clean(_ text: String, _ before: String = "", dictating: Bool = false, pasted: Bool = false, at now: Double = 1) -> String? { echo.cleaned(text, before: before, dictating: dictating, pasted: pasted, at: now) }
        precondition(clean("Hallo mein Schatz") == nil)   // nothing was sent
        echo.went("Hallo mein Schatz, wie geht es dir", at: 0)
        // The same words once more, also with other capitals and marks.
        precondition(clean("Hallo mein Schatz, wie geht es dir") == "")
        precondition(clean("hallo mein Schatz wie geht es dir?") == "")
        // What is said after it stays.
        precondition(clean("Hallo mein Schatz, wie geht es dir. Ich komme gleich") == "Ich komme gleich")
        // Still listening: the time begins anew with every echo.
        precondition(clean("Hallo mein Schatz, wie geht es dir", at: 4.5) == "")
        precondition(clean("Hallo mein Schatz, wie geht es dir", at: 9) == nil)
        // Typed by hand, letter by letter.
        echo.went("Ja genau", at: 0)
        var typed = ""
        for letter in "Ja genau" { let before = typed; typed.append(letter); precondition(clean(typed, before) == nil) }
        // Something else, or only its beginning.
        precondition(clean("Ja genauso meine ich das") == nil)
        precondition(clean("Ganz anders") == nil)
        // One word alone only while somebody dictates: a keyboard puts whole words in as well.
        echo.went("Okay", at: 0)
        precondition(clean("Okay") == nil); precondition(clean("Okay", dictating: true) == "")
        // Whoever pastes means it.
        echo.went("Hallo mein Schatz", at: 0)
        precondition(clean("Hallo mein Schatz", pasted: true) == nil); precondition(clean("Hallo mein Schatz") == nil)
        echo.went("💗", at: 0); precondition(clean("💗", dictating: true) == nil)
        echo.went("   ", at: 0); precondition(clean("Hallo du", dictating: true) == nil)
        print("DraftEcho ok")
    }
}
