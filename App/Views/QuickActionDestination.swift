import SwiftUI

struct QuickActionDestination:View {
    let action:HomeQuickAction
    @Environment(AppState.self) private var app
    /// Every page on its own. As one type with forty branches, each opening would first have to put all pages together.
    var body:some View {page}
    private var page:AnyView {switch action {
    case .wake:AnyView(WakeComposerView())
    case .together:AnyView(LoveHubView())
    case .experience:AnyView(ExperienceView())
    case .cinema:AnyView(CinemaView())
    case .homeKit:AnyView(HomeKitView())
    case .airplay:AnyView(TVSettingsView())
    case .documents:AnyView(DocumentsView())
    case .poop:AnyView(DropPoopView())
    case .logPoop:AnyView(DropPoopView(openComposer:true))
    case .momentMap:AnyView(MomentsView(mapOnOpen:true))
    case .moments:AnyView(MomentsView())
    case .captureMoment:AnyView(MomentsView(captureOnOpen:true))
    case .instant:AnyView(InstantGalleryView())
    case .studio:AnyView(FartStudioView())
    case .playlist:AnyView(EveningPlaylistView())
    case .journal:AnyView(SharedJournalView())
    case .feed:AnyView(SharedJournalView(showFeed:true))
    case .messenger,.home:AnyView(MessengerView())
    case .nearby:AnyView(NearbyView())
    case .map:AnyView(PartnerMapView())
    case .health:AnyView(HealthDashboardView())
    case .countdowns:AnyView(CountdownHubView())
    case .planner:AnyView(PlannerView())
    case .ritual:AnyView(EveningRitualView())
    case .notes:AnyView(TogetherView())
    case .live:AnyView(LiveActivitySettingsView())
    case .updates:AnyView(AppUpdateView())
    case .aiSummary:AnyView(AIDaySummaryView())
    case .diary:AnyView(DiaryView())
    case .aiChat:AnyView(AIChatEntryView())
    case .companion:AnyView(CompanionView())
    case .groupChat:AnyView(GroupChatView())
    case .status:AnyView(StatusEditorView())
    case .partner:AnyView(PartnerPage())
    case .profile:AnyView(SettingsView())
    case .recordFart:AnyView(FartRecorderView(autoStart:true))
    case .walkie:AnyView(WalkieView())
    case .question:AnyView(DailyQuestionView())
    case .loveNotes:AnyView(LoveNotesView())
    case .timeline:AnyView(JourneyView(initialTrip:app.openedTrip))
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
