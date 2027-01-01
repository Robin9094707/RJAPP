import CoreGraphics
import Foundation

@main enum ChatScrollSmoke {
    static func main() {
        // Places: whatever happens above or below, the row somebody reads stays where it is.
        var random = SystemRandomNumberGenerator()
        func height(_ id: String) -> CGFloat { CGFloat(abs(id.hashValue % 300) + 20) }
        var places = ChatPlaces()
        var ids = (1000..<1060).map { "m\($0)" }
        places.set(ids, anchor: nil, height: height)
        func check() {
            for index in places.ids.indices.dropFirst() { precondition(abs(places.tops[index] - places.bottom(index - 1) - places.spacing) < 0.01) }
            let upper = CGFloat.random(in: places.minY...places.maxY, using: &random), rows = places.rows(from: upper, to: upper + 800)
            for index in places.ids.indices { precondition(rows.contains(index) == (places.bottom(index) >= upper && places.tops[index] <= upper + 800)) }
        }
        check()
        var older = 1000, newer = 1060
        for step in 0..<400 {
            let reading = ids.randomElement(using: &random)!, before = places.top(reading)!
            switch step % 4 {
            case 0: ids = (older - 50..<older).map { "m\($0)" } + ids; older -= 50
            case 1: ids.append("m\(newer)"); newer += 1
            case 2: if let other = ids.indices.randomElement(using: &random), ids[other] != reading { ids.remove(at: other) }
            default: if ids.count > 700 { ids = ids.contains(reading) && ids.firstIndex(of: reading)! < 500 ? Array(ids.prefix(600)) : Array(ids.suffix(600)) }
            }
            guard ids.contains(reading) else { places.set(ids, anchor: nil, height: height); check(); continue }
            places.set(ids, anchor: reading, height: height)
            precondition(places.top(reading) == before); check()
        }
        // A row that turns out taller moves only the side it may move.
        let middle = places.ids.count / 2, top = places.tops[middle], bottom = places.bottom(middle), first = places.minY, last = places.maxY
        places.resize(middle, places.heights[middle] + 70, up: true); precondition(places.bottom(middle) == bottom && places.minY == first - 70 && places.maxY == last)
        let now = places.tops[middle]
        places.resize(middle, places.heights[middle] - 30, up: false); precondition(places.tops[middle] == now && places.maxY == last - 30 && now == top - 70); check()
        // Everything gone, then something again.
        places.set([], anchor: nil, height: height); precondition(places.isEmpty && places.rows(from: 0, to: 900).isEmpty)
        places.set(["a"], anchor: "b", height: height); precondition(places.rows(from: -10, to: 10) == 0..<1)

        // The reading position is a choice.
        var chat = ChatScroll()
        precondition(chat.follows)
        chat.interaction(true); chat.moved(gap: 48); precondition(!chat.follows && chat.touching)
        chat.interaction(false); precondition(!chat.follows)
        chat.moved(gap: -20); precondition(chat.follows)
        chat.moved(gap: .nan); precondition(chat.follows)
        chat.select(end: false); precondition(!chat.follows)
        chat.select(end: true); precondition(chat.follows)
        // The keyboard takes the conversation along and never pushes it past its end.
        precondition(ChatScroll.carry(300, offset: 500, start: -100, end: 800) == 800)
        precondition(ChatScroll.carry(300, offset: 400, start: -100, end: 1200) == 700)
        precondition(ChatScroll.carry(-300, offset: 50, start: -100, end: 1200) == -100)
        print("ChatScroll OK")
    }
}
