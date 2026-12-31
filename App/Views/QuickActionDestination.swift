import SwiftUI

struct QuickActionDestination:View {
    let action:HomeQuickAction
    @Environment(AppState.self) private var app
    var body:some View {switch action {
    case .wake:WakeComposerView()
    case .together:LoveHubView()
    case .experience:ExperienceView()
    case .cinema:CinemaView()
    case .homeKit:HomeKitView()
    case .airplay:TVSettingsView()
    case .documents:DocumentsView()
    case .poop:DropPoopView()
    case .logPoop:DropPoopView(openComposer:true)
    case .momentMap:MomentsView(mapOnOpen:true)
    case .moments:MomentsView()
    case .captureMoment:MomentsView(captureOnOpen:true)
    case .instant:InstantGalleryView()
    case .studio:FartStudioView()
    case .playlist:EveningPlaylistView()
    case .journal:SharedJournalView()
    case .feed:SharedJournalView(showFeed:true)
    case .messenger,.home:MessengerView()
    case .nearby:NearbyView()
    case .map:PartnerMapView()
    case .health:HealthDashboardView()
    case .countdowns:CountdownHubView()
    case .planner:PlannerView()
    case .ritual:EveningRitualView()
    case .notes:TogetherView()
    case .live:LiveActivitySettingsView()
    case .updates:AppUpdateView()
    case .aiSummary:AIDaySummaryView()
    case .diary:DiaryView()
    case .aiChat:AIChatEntryView()
    case .companion:CompanionView()
    case .groupChat:GroupChatView()
    case .status:StatusEditorView()
    case .partner:PartnerPage()
    case .profile:SettingsView()
    case .recordFart:FartRecorderView(autoStart:true)
    case .walkie:WalkieView()
    case .question:DailyQuestionView()
    case .loveNotes:LoveNotesView()
    case .timeline:JourneyView(initialTrip:app.openedTrip)
    }}
}

extension HomeQuickAction {
    /// One color per area, the same everywhere in the app.
    var tint:Color {switch self {
    case .loveNotes,.home,.together,.messenger,.partner,.countdowns,.groupChat:LovePalette.pink
    case .walkie,.wake,.recordFart,.poop,.logPoop,.live:LovePalette.coral
    case .cinema,.airplay,.playlist,.studio,.ritual,.question,.diary,.aiChat,.companion,.aiSummary,.journal:LovePalette.violet
    case .timeline,.map,.momentMap,.nearby,.homeKit,.health:LovePalette.cyan
    default:LovePalette.blue
    }}
}
