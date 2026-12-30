import Foundation

enum HomeQuickAction:String,Codable,CaseIterable,Identifiable,Sendable {
    case wake,home,together,experience,cinema,homeKit,airplay,documents,moments,captureMoment,instant,studio,recordFart,playlist,journal,feed,messenger,status,partner,nearby,map,health,countdowns,planner,ritual,notes,live,profile,updates,aiSummary,poop,logPoop,momentMap,walkie,question,diary,aiChat,companion,groupChat,loveNotes,timeline
    var id:String{rawValue}
    var title:String {switch self {
    case .loveNotes:"Etwas malen";case .timeline:"Unsere Wege";case .wake:"Sanft wecken";case .home:"Wir";case .together:"Für uns";case .experience:"Erleben";case .cinema:"Kino";case .homeKit:"Zuhause";case .airplay:"AirPlay";case .documents:"Dokumente";case .poop:"Drop-Poop";case .logPoop:"Drop setzen";case .momentMap:"Momentkarte";case .moments:"Momente";case .captureMoment:"Aufnehmen";case .instant:"BeReal";case .studio:"Furzstudio";case .recordFart:"Notfallfurz";case .playlist:"Unser Abend";case .journal:"Unser Tag";case .feed:"Neuigkeiten";case .messenger:"Nachrichten";case .status:"Mein Status";case .partner:"Lieblingsmensch";case .nearby:"Nahsuche";case .map:"Karte";case .health:"Health & Schlaf";case .countdowns:"Countdowns";case .planner:"Planung";case .ritual:"Abendritual";case .notes:"Notizen";case .live:"Live-Aktivität";case .profile:"Mein Profil";case .updates:"App-Update";case .aiSummary:"KI-Rückblick";case .walkie:"Funk";case .question:"Frage des Tages";case .diary:"Tagebuch";case .aiChat:"KI-Chat";case .companion:"KI & Tagebuch";case .groupChat:"Gruppenchat"
    }}
    var symbol:String {switch self {
    case .loveNotes:"paintbrush.pointed.fill";case .timeline:"point.bottomleft.forward.to.point.topright.scurvepath.fill";case .wake:"sunrise.fill";case .home:"heart.fill";case .together:"person.2.fill";case .experience:"sparkles";case .cinema:"play.tv.fill";case .homeKit:"house.fill";case .airplay:"airplay.video";case .documents:"folder.fill";case .poop:"toilet.fill";case .logPoop:"plus.circle.fill";case .momentMap:"map.fill";case .moments:"photo.stack";case .captureMoment:"camera.fill";case .instant:"camera.on.rectangle.fill";case .studio:"waveform";case .recordFart:"cloud.fill";case .playlist:"play.square.stack.fill";case .journal:"book.closed.fill";case .feed:"sparkles.rectangle.stack";case .messenger:"bubble.left.and.bubble.right.fill";case .status:"person.crop.circle.badge.clock";case .partner:"heart.fill";case .nearby:"dot.radiowaves.left.and.right";case .map:"map.fill";case .health:"heart.text.square.fill";case .countdowns:"calendar.badge.heart";case .planner:"calendar";case .ritual:"moon.stars.fill";case .notes:"note.text";case .live:"livephoto";case .profile:"person.crop.circle";case .updates:"arrow.down.app";case .aiSummary:"sparkles";case .walkie:"antenna.radiowaves.left.and.right";case .question:"bubble.left.and.text.bubble.right.fill";case .diary:"book.pages.fill";case .aiChat:"ellipsis.bubble.fill";case .companion:"wand.and.sparkles";case .groupChat:"person.3.fill"
    }}
    var immediate:Bool {[.recordFart,.status,.partner,.profile].contains(self)}
}
struct HomeShortcut:Codable,Hashable,Identifiable,Sendable {
    var id:String=UUID().uuidString
    var action:HomeQuickAction
    var title:String
    init(action:HomeQuickAction){self.action=action;title=action.title}
    static let standardActions:[Self]=[HomeQuickAction.nearby,.messenger,.wake,.status].map{Self(action:$0)}
    static let standardTabs:[Self]=[HomeQuickAction.home].map{Self(action:$0)}+[chatTab]+[HomeQuickAction.together,.experience,.map].map{Self(action:$0)}
    /// A fixed id: the tab must stay the same one after every sync.
    static var chatTab:Self {var tab=Self(action:.messenger);tab.id="7C0B4E52-3F0A-4C11-9B1E-5A2D0C120001";tab.title="Chat";return tab}
    static let standard:[Self]=[HomeQuickAction.moments,.captureMoment,.playlist,.instant,.status,.journal].map{Self(action:$0)}
}
