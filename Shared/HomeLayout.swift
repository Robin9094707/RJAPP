import Foundation

enum HomeCardKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case shortcuts, cinema, homeKit, eveningPlayer, dailyJournal, companion, documents, heart, partner, quickActions, studio, messenger, history, planner, instant, milestone, health, live, delivery, relationship, poop, walkie, question, loveNotes, timeline
    var id: String { rawValue }
    var title: String {
        switch self {
        case .shortcuts: "Meine Schnellzugriffe"
        case .cinema: "Unser gemeinsames Kino"
        case .homeKit: "Unser Zuhause & Kameras"
        case .eveningPlayer: "Abendplayer"
        case .dailyJournal: "Unser Tagesrückblick"
        case .companion: "KI & Tagebuch"
        case .documents: "Gemeinsame Dokumente"
        case .heart: "Herzgedanken"
        case .partner: "Mein Lieblingsmensch"
        case .quickActions: "Schnellaktionen"
        case .studio: "Furzstudio"
        case .messenger: "Unser Gespräch"
        case .history: "Herzchronik"
        case .planner: "Unsere Planung"
        case .instant: "Fotowünsche"
        case .milestone: "Jahrestag & Countdowns"
        case .health: "Schlaf & Wohlgefühl"
        case .live: "Live-Aktivität"
        case .delivery: "Push & Wecker"
        case .relationship: "Unsere Beziehungsmonate"
        case .poop: "Drop-Poop"
        case .walkie: "Funk"
        case .question: "Frage des Tages"
        case .loveNotes: "Gemalt & geschickt"
        case .timeline: "Unsere Wege"
        }
    }
    var symbol: String {
        switch self {
        case .shortcuts: "square.grid.2x2"
        case .cinema: "play.tv.fill"
        case .homeKit: "house.fill"
        case .eveningPlayer: "play.square.stack.fill"
        case .dailyJournal: "book.closed.fill"
        case .companion: "wand.and.sparkles"
        case .documents: "folder.fill"
        case .heart: "heart.fill"
        case .partner: "person.crop.circle.fill"
        case .quickActions: "square.grid.2x2.fill"
        case .studio: "wind"
        case .messenger: "bubble.left.and.bubble.right.fill"
        case .history: "heart.text.square.fill"
        case .planner: "calendar.badge.clock"
        case .instant: "camera.fill"
        case .milestone: "calendar.badge.heart"
        case .health: "moon.zzz.fill"
        case .live: "livephoto"
        case .delivery: "checkmark.shield.fill"
        case .relationship: "heart.circle.fill"
        case .poop: "toilet.fill"
        case .walkie: "antenna.radiowaves.left.and.right"
        case .question: "bubble.left.and.text.bubble.right.fill"
        case .loveNotes: "paintbrush.pointed.fill"
        case .timeline: "point.bottomleft.forward.to.point.topright.scurvepath.fill"
        }
    }
}
enum HomeCardSize: String, Codable, CaseIterable, Sendable { case compact, large }
struct HomeCard: Codable, Hashable, Identifiable, Sendable {
    var kind: HomeCardKind
    var size: HomeCardSize = .large
    var id: String { kind.rawValue }
}
struct HomeLayout: Codable, Hashable, Sendable {
    var cards: [HomeCard] = ([HomeCardKind.loveNotes,.question,.walkie,.timeline] + HomeCardKind.allCases.filter { ![.loveNotes,.question,.walkie,.timeline].contains($0) }).map { HomeCard(kind: $0) }
    var theme: String = "rose"
    var title: String = "Euer kleines Wir."
    var shortcuts:[HomeShortcut]=HomeShortcut.standard
    var actions:[HomeShortcut]=HomeShortcut.standardActions
    var tabs: [HomeShortcut] = HomeShortcut.standardTabs
    var layoutVersion = 5
    static let standard = HomeLayout()
    enum CodingKeys:String,CodingKey {case cards,theme,title,shortcuts,tabs,layoutVersion,actions}
    init(){}
    init(from decoder:Decoder)throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        cards=try c.decodeIfPresent([HomeCard].self,forKey:.cards) ?? HomeCardKind.allCases.map{HomeCard(kind:$0)}
        theme=try c.decodeIfPresent(String.self,forKey:.theme) ?? "rose"
        title=try c.decodeIfPresent(String.self,forKey:.title) ?? "Euer kleines Wir."
        actions=try c.decodeIfPresent([HomeShortcut].self,forKey:.actions) ?? HomeShortcut.standardActions
        tabs=try c.decodeIfPresent([HomeShortcut].self,forKey:.tabs) ?? HomeShortcut.standardTabs
        layoutVersion=try c.decodeIfPresent(Int.self,forKey:.layoutVersion) ?? 0
        if layoutVersion < 2 {
            cards = [HomeCardKind.shortcuts,.cinema,.homeKit,.eveningPlayer,.dailyJournal].filter { kind in !cards.contains { $0.kind == kind } }.map { HomeCard(kind:$0) } + cards
            layoutVersion = 2
        }
        if layoutVersion < 3 {
            // 7.0: the question of the day and the walkie-talkie join the top of the page once.
            cards = [HomeCardKind.question,.walkie].filter { kind in !cards.contains { $0.kind == kind } }.map { HomeCard(kind:$0) } + cards
            layoutVersion = 3
        }
        if layoutVersion < 4 {
            // 8.0: the AI & diary card appears once, right after the daily journal.
            cards.removeAll { $0.kind == .companion }
            let index = cards.firstIndex { $0.kind == .dailyJournal }.map { $0 + 1 } ?? min(1, cards.count)
            cards.insert(HomeCard(kind: .companion), at: index)
            layoutVersion = 4
        }
        if layoutVersion < 5 {
            // 11.0: drawings and the timeline join the top of the page once.
            cards = [HomeCardKind.loveNotes,.timeline].filter { kind in !cards.contains { $0.kind == kind } }.map { HomeCard(kind:$0,size:$0 == .timeline ? .compact:.large) } + cards
            layoutVersion = 5
        }
        shortcuts=try c.decodeIfPresent([HomeShortcut].self,forKey:.shortcuts) ?? HomeShortcut.standard
    }
}
extension HomeLayout {
    private static let chatTabKey = "rjlove.chat-tab-removed"
    var hasChatTab: Bool { tabs.contains { $0.action == .messenger } }
    /// 12.1.0: the chat has its own tab. It joins layouts saved earlier unless there is no room or it was removed on purpose.
    /// Kept on this iPhone, because older servers do not store new layout versions.
    var withChatTab: Self {
        guard !hasChatTab, tabs.count < 5, !UserDefaults.standard.bool(forKey: Self.chatTabKey) else { return self }
        var layout = self
        layout.tabs.insert(.chatTab, at: min(1, tabs.count))
        return layout
    }
    func rememberChatTab() { UserDefaults.standard.set(!hasChatTab, forKey: Self.chatTabKey) }
}
struct UserPreferences: Codable, Sendable {
    var dashboard: HomeLayout
    var revision: Int
}
