import Foundation
@main struct PreferencesSmoke {
    static func main() throws {
        let old=Data(#"{"cards":[{"kind":"heart","size":"compact"}],"theme":"ocean","title":"Meine Seite","shortcuts":[]}"#.utf8)
        let migrated=try JSONDecoder().decode(HomeLayout.self,from:old)
        precondition(migrated.cards.contains {$0.kind == .homeKit})
        precondition(migrated.cards.prefix(4).map(\.kind) == [.loveNotes,.timeline,.question,.walkie] && migrated.layoutVersion == 5)
        let companion=migrated.cards.firstIndex {$0.kind == .companion}, journal=migrated.cards.firstIndex {$0.kind == .dailyJournal}
        precondition(companion != nil && companion == journal.map {$0+1})
        precondition(migrated.tabs.map(\.action) == [.home,.messenger,.together,.experience,.map])
        // Layouts saved before 12.1 get the chat tab, but never a sixth one.
        var four=migrated;four.tabs.remove(at:1)
        precondition(four.withChatTab.tabs.map(\.action) == migrated.tabs.map(\.action))
        four.tabs += [HomeShortcut(action:.documents)]
        precondition(four.withChatTab.tabs.count == 5 && !four.withChatTab.hasChatTab)
        var layout=migrated;layout.cards=[];layout.tabs=[HomeShortcut(action:.documents)]
        let saved=try JSONDecoder().decode(HomeLayout.self,from:JSONEncoder().encode(layout))
        precondition(saved.cards.isEmpty && saved.tabs.first?.action == .documents)
        print("Layout migration and empty dashboard passed.")
    }
}
