import SwiftUI

struct InstantGalleryView:View {
    @Environment(AppState.self) private var app
    @State private var creating=false
    @State private var deleting:SharedRecord?
    @State private var editing:SharedRecord?
    @State private var selectedDay=Date.now
    @State private var nudged=false
    private var photos:[SharedRecord]{app.records.filter{$0.kind == .instant}.sorted{(JournalDates.date($0) ?? .distantPast)>(JournalDates.date($1) ?? .distantPast)}}
    private var dayPhotos:[SharedRecord]{photos.filter{Calendar.current.isDate(JournalDates.date($0) ?? .distantPast,inSameDayAs:selectedDay)}}
    private var requests:[SharedRecord]{app.incomingPhotoRequests}
    var body:some View {
        ScrollView {LazyVStack(alignment:.leading,spacing:22) {
            introduction
            VStack(alignment:.leading,spacing:10) {
                HStack{Label("Euer Fotokalender",systemImage:"calendar").font(.headline);Spacer();Button("Heute"){selectedDay = .now}}
                PhotoCalendarView(selection:$selectedDay,photos:photos)
                Text("Die rosa Zahl zeigt eure BeReal-Fotos an diesem Tag. Maßgeblich ist die gespeicherte Aufnahmezeit.").font(.caption).foregroundStyle(.secondary)
            }.loveCard()
            HStack(alignment:.firstTextBaseline) {
                VStack(alignment:.leading,spacing:5) {Text(selectedDay.formatted(.dateTime.weekday(.wide))).font(.caption.bold()).foregroundStyle(LovePalette.pink);Text(selectedDay.formatted(date:.long,time:.omitted)).font(.title2.bold())}
                Spacer();Text("\(dayPhotos.count) Fotos").font(.caption.bold()).foregroundStyle(.secondary)
            }
            NavigationLink{SharedJournalView(initialDay:selectedDay)}label:{Label("Diesen Tag gemeinsam ansehen",systemImage:"sparkles.rectangle.stack.fill").frame(maxWidth:.infinity)}.buttonStyle(.glass)
            if dayPhotos.isEmpty {ContentUnavailableView("Platz für euer echtes Leben",systemImage:"camera.on.rectangle",description:Text("An diesem Tag gibt es noch kein BeReal. Auch die leisen Tage gehören zu euch."))}
            ForEach(dayPhotos){photo in photoCard(photo)}
            if !requests.isEmpty {DisclosureGroup("Offene Fotowünsche · \(requests.count)") {ForEach(requests){request in
                HStack{Text(request.payload.title ?? "Ein Fotowunsch").font(.subheadline);Spacer();if request.payload.targetID==app.me?.id{Button("Beantworten"){UserDefaults.standard.removeObject(forKey:"rjlove.photo-skip."+request.id);app.pendingPhotoRequest=request}}else{Image(systemName:"clock").foregroundStyle(.secondary)}}.padding(.vertical,8)
            }}.loveCard()}
        }.padding(20)}.background(LoveBackground()).chatReturn().navigationTitle("Unser BeReal").navigationBarTitleDisplayMode(.inline)
        .sheet(item:$editing){MomentMetadataEditor(record:$0)}
        .sheet(isPresented:$creating){PhotoWishSheet{nudged=false}}
        .alert("Foto für beide zurückrufen?",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}})){Button("Zurückrufen",role:.destructive){if let photo=deleting{Task{_ = await app.deleteRecord(photo)}};deleting=nil};Button("Abbrechen",role:.cancel){deleting=nil}}
        .task{await app.loadRecordArchive(kind:.instant);_ = try? await app.refreshPhotoRequests()}
        .refreshable{_ = await app.syncNow(showErrors:false);await app.loadRecordArchive(kind:.instant)}
    }
    private var introduction: some View {
        VStack(spacing: 0) {
            Button { creating = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "camera.fill").font(.title2.weight(.semibold)).foregroundStyle(.white).frame(width: 56, height: 56).background(LovePalette.pink.gradient, in: Circle())
                    VStack(alignment: .leading, spacing: 2) { Text("Wünsch dir ein Foto").font(.title3.weight(.bold)); Text("Text anpassen, antippen, fertig.").font(.subheadline).foregroundStyle(.secondary) }
                    Spacer(minLength: 0); Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundStyle(.tertiary)
                }.contentShape(Rectangle())
            }.buttonStyle(.lovePress).accessibilityIdentifier("photo-request-create")
            if let request = app.outgoingPhotoRequest { Divider().padding(.vertical, 15); waiting(request) }
            if let line = InstantClock.shared.line { Label(line, systemImage: "stopwatch").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12) }
        }.loveCard().animation(.smooth(duration: 0.3), value: app.outgoingPhotoRequest?.id)
    }
    private func waiting(_ request: SharedRecord) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "hourglass").font(.headline).foregroundStyle(LovePalette.violet).frame(width: 38, height: 38).background(LovePalette.violet.opacity(0.13), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(request.payload.title ?? "Bitte lächeln").font(.subheadline.weight(.semibold)).lineLimit(3)
                Text(app.sendingPhotoRequest ? "Wird gesendet …" : "Wartet" + (request.createdAt.rjDate.map { ", verfällt " + $0.addingTimeInterval(12 * 3600).formatted(.relative(presentation: .named)) } ?? "")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button(nudged ? "Erinnert" : "Erinnern") { Task { if await app.nudgePhotoRequest(request) { nudged = true } } }.font(.subheadline.weight(.semibold)).buttonStyle(.glass).disabled(app.sendingPhotoRequest || app.nudgingPhotoRequest || nudged).accessibilityIdentifier("photo-request-nudge")
        }
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 18)).contextMenu { Button("Für beide löschen", systemImage: "trash", role: .destructive) { Task { _ = await app.recallPhotoRequest(request) } } }
        .accessibilityElement(children: .contain).accessibilityIdentifier("outgoing-photo-request")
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
