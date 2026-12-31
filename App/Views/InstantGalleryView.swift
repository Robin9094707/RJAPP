import SwiftUI

struct InstantGalleryView:View {
    @Environment(AppState.self) private var app
    @State private var creating=false
    @State private var title="Bitte lächeln, nur für mich 💗"
    @State private var sendingRequest=false
    @State private var sent=false
    @State private var requestID=UUID().uuidString
    @State private var deleting:SharedRecord?
    @State private var editing:SharedRecord?
    @State private var selectedDay=Date.now
    @State private var recalling:SharedRecord?
    @State private var nudged=false
    private var photos:[SharedRecord]{app.records.filter{$0.kind == .instant}.sorted{(JournalDates.date($0) ?? .distantPast)>(JournalDates.date($1) ?? .distantPast)}}
    private var dayPhotos:[SharedRecord]{photos.filter{Calendar.current.isDate(JournalDates.date($0) ?? .distantPast,inSameDayAs:selectedDay)}}
    private var requests:[SharedRecord]{app.records.filter{$0.kind == .photo_request && $0.payload.targetID==app.me?.id && $0.payload.completed != true}}
    var body:some View {
        ScrollView {LazyVStack(alignment:.leading,spacing:22) {
            introduction
            if let request=app.outgoingPhotoRequest {outgoingCard(request)}
            VStack(alignment:.leading,spacing:10) {
                HStack{Label("Euer Fotokalender",systemImage:"calendar").font(.headline);Spacer();Button("Heute"){selectedDay = .now}}
                PhotoCalendarView(selection:$selectedDay,photos:photos)
                Text("Die rosa Zahl zeigt eure BeReal-Fotos an diesem Tag. Maßgeblich ist die gespeicherte Aufnahmezeit.").font(.caption).foregroundStyle(.secondary)
            }.loveCard()
            HStack(alignment:.firstTextBaseline) {
                VStack(alignment:.leading,spacing:5) {Text(selectedDay.formatted(.dateTime.weekday(.wide))).font(.caption.bold()).foregroundStyle(LovePalette.pink);Text(selectedDay.formatted(date:.long,time:.omitted)).font(.title2.bold())}
                Spacer();Text("\(dayPhotos.count) Fotos").font(.caption.bold()).foregroundStyle(.secondary)
            }
            NavigationLink{SharedJournalView(initialDay:selectedDay)}label:{Label("Diesen Tag gemeinsam ansehen",systemImage:"sparkles.rectangle.stack.fill").frame(maxWidth:.infinity)}.buttonStyle(.bordered)
            if dayPhotos.isEmpty {ContentUnavailableView("Platz für euer echtes Leben",systemImage:"camera.on.rectangle",description:Text("An diesem Tag gibt es noch kein BeReal. Auch die leisen Tage gehören zu euch."))}
            ForEach(dayPhotos){photo in photoCard(photo)}
            if !requests.isEmpty {DisclosureGroup("Offene Fotowünsche · \(requests.count)") {ForEach(requests){request in
                HStack{Text(request.payload.title ?? "Ein Fotowunsch").font(.subheadline);Spacer();if request.payload.targetID==app.me?.id{Button("Beantworten"){UserDefaults.standard.removeObject(forKey:"rjlove.photo-skip."+request.id);app.pendingPhotoRequest=request}}else{Image(systemName:"clock").foregroundStyle(.secondary)}}.padding(.vertical,8)
            }}.loveCard()}
        }.padding(20)}.background(LoveBackground()).chatReturn().navigationTitle("Unser BeReal").navigationBarTitleDisplayMode(.inline)
        .sheet(item:$editing){MomentMetadataEditor(record:$0)}
        .alert("Ein Foto für dich",isPresented:$creating){TextField("Fotowunsch",text:$title);Button("Wünschen"){sendingRequest=true;Task{if await app.requestPhoto(title:title,id:requestID){sent=true};requestID=UUID().uuidString;sendingRequest=false}};Button("Abbrechen",role:.cancel){}}
        .confirmationDialog("Fotowunsch zurückrufen?",isPresented:Binding(get:{recalling != nil},set:{if !$0{recalling=nil}}),titleVisibility:.visible){Button("Fotowunsch zurückrufen",role:.destructive){if let request=recalling{Task{_ = await app.recallPhotoRequest(request)}};recalling=nil};Button("Behalten",role:.cancel){recalling=nil}}message:{Text("Dein Gegenüber kann diesen Wunsch danach nicht mehr beantworten. Ein bereits fertig gesendetes Foto wird nicht gelöscht.")}
        .alert("Foto für beide zurückrufen?",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}})){Button("Zurückrufen",role:.destructive){if let photo=deleting{Task{_ = await app.deleteRecord(photo)}};deleting=nil};Button("Abbrechen",role:.cancel){deleting=nil}}
        .task{await app.loadRecordArchive(kind:.instant);_ = try? await app.refreshPhotoRequests()}
        .refreshable{_ = await app.syncNow(showErrors:false);await app.loadRecordArchive(kind:.instant)}
    }
    private var introduction:some View {
        VStack(alignment:.leading,spacing:16) {
            LoveEyebrow(text:"Echte Augenblicke. Unser kleines Leben.")
            HStack{Text("Ein Tag. Ein Blick.\nGanz viel wir.").font(.system(size:33,weight: .bold, design: .rounded));Spacer(minLength:0);Image(systemName:"camera.on.rectangle.fill").font(.system(size:46)).foregroundStyle(LovePalette.pink.gradient)}
            Text("Blättert durch eure Tage und findet das Lächeln dazwischen. Ein Fotowunsch öffnet beim Gegenüber die sichtbare Kamera, wenn die App geöffnet und die Funktion erlaubt ist.").font(.subheadline).foregroundStyle(.secondary)
            Button(sendingRequest ? "Wird gewünscht …":"Ein Foto wünschen",systemImage:"camera.badge.ellipsis"){creating=true}.disabled(sendingRequest || app.sendingPhotoRequest || app.outgoingPhotoRequest != nil || app.recallingPhotoRequest).buttonStyle(.borderedProminent).controlSize(.large)
            if let line=InstantClock.shared.line {Label(line,systemImage:"stopwatch").font(.caption).foregroundStyle(.secondary)}
            if sent,app.outgoingPhotoRequest != nil {Label("Fotowunsch gesendet",systemImage:"checkmark.circle.fill").foregroundStyle(.green).accessibilityIdentifier("photo-request-sent")}
        }.loveCard()
    }
    private func outgoingCard(_ request:SharedRecord)->some View {
        VStack(alignment:.leading,spacing:16){
            HStack(spacing:12){LoveIcon(symbol:"paperplane.fill",tint:LovePalette.violet);VStack(alignment:.leading,spacing:4){Text("Dein Fotowunsch wartet").font(.headline);Text("Bei "+(app.partner?.displayName ?? "deinem Lieblingsmenschen")).font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:"clock").foregroundStyle(LovePalette.violet)}
            Text(request.payload.title ?? "Bitte lächeln").font(.system(.title3,design: .rounded).weight(.semibold))
            if let date=request.createdAt.rjDate{Text("Gesendet "+date.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)}
            Text("Ein Wunsch nach dem anderen. Sobald das Foto da ist, du zurückrufst oder der Wunsch nach 12 Stunden abläuft, kannst du einen neuen senden.").font(.subheadline).foregroundStyle(.secondary)
            if let expiry=request.createdAt.rjDate?.addingTimeInterval(12*3600) {Label("Läuft "+expiry.formatted(.relative(presentation:.named))+" ab",systemImage:"hourglass").font(.caption).foregroundStyle(.secondary)}
            HStack(spacing:10){
                Button(app.nudgingPhotoRequest ? "Erinnert …":"Sanft erinnern",systemImage:"bell.badge"){Task{if await app.nudgePhotoRequest(request){nudged=true}}}.buttonStyle(.borderedProminent).tint(LovePalette.violet).disabled(app.nudgingPhotoRequest || nudged)
                Button(app.recallingPhotoRequest ? "Wird zurückgerufen …":"Zurückrufen",systemImage:"arrow.uturn.backward"){recalling=request}.buttonStyle(.bordered).disabled(app.recallingPhotoRequest).accessibilityIdentifier("photo-request-recall")
            }
            if nudged {Label("Erinnerung gesendet. Dein Lieblingsmensch bekommt eine Mitteilung.",systemImage:"checkmark.circle.fill").font(.caption).foregroundStyle(.green)}
        }.loveCard().accessibilityIdentifier("outgoing-photo-request")
    }
    private func photoCard(_ photo:SharedRecord)->some View {
        VStack(alignment:.leading,spacing:14) {
            HStack{PartnerAvatar(name:photo.ownerID==app.me?.id ? app.me?.displayName ?? "Du":app.partner?.displayName ?? "Dein Lieblingsmensch",size:34,mine:photo.ownerID==app.me?.id);VStack(alignment:.leading){Text(photo.ownerID==app.me?.id ? "Dein Jetzt":"Ein Blick von "+(app.partner?.displayName ?? "deinem Lieblingsmenschen")).font(.subheadline.bold());if let date=JournalDates.date(photo){Text(date.formatted(date:.omitted,time:.shortened)).font(.caption).foregroundStyle(.secondary)}};Spacer();if photo.ownerID==app.me?.id{Menu{Button("Beschreiben",systemImage:"pencil"){editing=photo};Button("Foto zurückrufen",systemImage:"trash",role:.destructive){deleting=photo}}label:{Image(systemName:"ellipsis.circle")}.accessibilityLabel("BeReal verwalten")}}
            MediaAttachmentView(record:photo)
            Text(photo.payload.caption?.isEmpty == false ? photo.payload.caption!:"Unser Jetzt").font(.system(.title3,design: .rounded).weight(.semibold)).accessibilityIdentifier("instant-photo-caption")
            PhotoPlaceView(payload:photo.payload)
            if photo.ownerID==app.me?.id {
                let seen=app.openedRecords.first{$0.recordID==photo.id && $0.userID != photo.ownerID}?.openedAt.rjDate
                Label(seen.map{"Angesehen "+$0.formatted(date:.abbreviated,time:.shortened)} ?? "Noch nicht angesehen",systemImage:seen==nil ? "eye.slash":"eye.fill").font(.caption.weight(.medium)).foregroundStyle(seen==nil ? Color.secondary:Color.blue)
            }
        }.loveCard().onScrollVisibilityChange(threshold:0.5){visible in if visible,photo.ownerID != app.me?.id{app.sawInstant(photo.id)}}
    }
}
