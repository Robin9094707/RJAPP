import Foundation

@main enum ChatScrollSmoke {
    static func main() {
        var chat = ChatScroll()
        func action() -> ChatScroll.Correction { chat.correction(idle: true, visible: true, newer: false) }
        for height in [-45.0, -320, -18, -600, -4] {
            chat.measure(height)
            precondition(action() == .follow)
            precondition(chat.correction(idle: true, visible: true, newer: true) == .none)
            precondition(chat.correction(idle: false, visible: true, newer: false) == .none)
            precondition(chat.correction(idle: true, visible: false, newer: false) == .none)
        }
        let pending = chat.generation
        chat.interaction(true)
        chat.measure(-48)
        precondition(action() == .none && pending != chat.generation)
        chat.interaction(false)
        // The last row is still close, even while the reader is deliberately above it.
        for n in 1...10000 {
            chat.measure(-Double(n % 480 + 4))
            precondition(action() == .none)
        }
        chat.select(end: true)
        precondition(action() == .follow)
        chat.measure(0)
        chat.select(end: false)
        chat.measure(-3200)
        precondition(action() == .none)
        chat.interaction(true)
        chat.measure(30)
        precondition(action() == .none)
        chat.interaction(false)
        precondition(action() == .closeHole)
        chat.measure(-2)
        precondition(action() == .none && chat.follows)
        chat.measure(.nan)
        precondition(chat.gap == -2)
        print("ChatScroll OK")
    }
}
