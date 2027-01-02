import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

struct LoveTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct LoveTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> LoveTimelineEntry {
        LoveTimelineEntry(
            date: .now,
            snapshot: WidgetSnapshot(
                partnerName: "Schatzi",
                partnerBattery: 82,
                partnerBatteryState: "unplugged",
                partnerNetwork: "wifi",
                partnerMotion: "Zu Fuß",
                partnerLastSeen: Date.now.rjISO8601,
                myThoughts: 4,
                partnerThoughts: 7,
                lastSync: Date.now.rjISO8601
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (LoveTimelineEntry) -> Void) {
        completion(LoveTimelineEntry(date: .now, snapshot: WidgetSharedStore.loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LoveTimelineEntry>) -> Void) {
        Task {
        async let told: Void = LoveWidgetLink.tell()
        let feed=await LoveWidgetLink.recent(); await told
        let now=Date.now;let snapshot=WidgetSharedStore.loadSnapshot().taking(feed)
        var dates=(0...24).map{now.addingTimeInterval(Double($0)*3600)}
        if let seen=snapshot.partnerLastSeen?.rjDate?.addingTimeInterval(WidgetStand.old+1),seen>now {dates.append(seen)}
        if let expiry=snapshot.distanceValidUntil?.rjDate,expiry>now {dates.append(expiry)}
        dates += (1...7).compactMap{Calendar.current.date(byAdding:.day,value:$0,to:Calendar.current.startOfDay(for:now))}
        completion(Timeline(entries:dates.sorted().map{LoveTimelineEntry(date:$0,snapshot:snapshot)},policy:.after(now.addingTimeInterval(20*60))))
        }
    }
}

struct RJLoveThoughtWidget: Widget {
    let kind = "RJLoveThoughtWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LoveTimelineProvider()) { entry in
            ThoughtWidgetView(entry: entry)
                .modifier(WidgetConnectionStatus()).containerBackground(for: .widget) {
                    LinearGradient(
                        colors: [Color(red: 0.11, green: 0.08, blue: 0.22), Color(red: 0.34, green: 0.08, blue: 0.26)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
        }
        .configurationDisplayName("Herzgedanke")
        .description("Ein Tipp schickt sofort ein Herz.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct ThoughtWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LoveTimelineEntry

    var body: some View {
        if family == .systemSmall {
            VStack(spacing: 9) {
                Text("Für \(entry.snapshot.partnerName)")
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
                Button(intent: SendThoughtIntent()) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 42))
                        .frame(width: 72, height: 72)
                        .widgetFill(.pink, in: Circle())
                }
                .buttonStyle(.plain)
                Text("Heute \(entry.snapshot.myThoughts)×")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.82))
            }
        } else {
            HStack(spacing: 16) {
                Button(intent: SendThoughtIntent()) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 38))
                        .frame(width: 76, height: 76)
                        .widgetFill(.pink, in: Circle())
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 7) {
                    Text("An \(entry.snapshot.partnerName) denken")
                        .font(.headline)
                        .foregroundStyle(.white)
                    HStack {
                        Label("Du \(entry.snapshot.myThoughts)×", systemImage: "heart.fill")
                        Label("Schatzi \(entry.snapshot.partnerThoughts)×", systemImage: "heart.circle.fill")
                    }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.76))
                    Text("Wird beim nächsten App-Sync gesendet")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
        }
    }
}

struct RJLoveStatusWidget: Widget {
    let kind = "RJLoveStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LoveTimelineProvider()) { entry in
            PartnerStatusWidgetView(entry: entry)
                .modifier(WidgetConnectionStatus()).containerBackground(for: .widget) {
                    LinearGradient(
                        colors: [Color(red: 0.02, green: 0.12, blue: 0.23), Color(red: 0.09, green: 0.28, blue: 0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .widgetURL(URL(string: "rjlove://map"))
        }
        .configurationDisplayName("Schatzi-Status")
        .description("Akku, Verbindung, Bewegung und letzter Stand auf einen Blick.")
        .supportedFamilies([.systemMedium]).pushHandler(LoveWidgetPushHandler.self)
    }
}

private struct PartnerStatusWidgetView: View {
    let entry: LoveTimelineEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Image(systemName: "location.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.cyan).widgetAccentable()
                Text(entry.snapshot.partnerName)
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Label(
                    entry.snapshot.partnerBattery.map { "\($0) %" } ?? "– %",
                    systemImage: entry.snapshot.partnerBatteryState == "charging" ? "battery.100percent.bolt" : "battery.75percent"
                )
                .font(.subheadline.bold())
                .foregroundStyle(entry.snapshot.partnerBatteryState == "charging" ? .green : .white)
            }
            HStack(spacing: 12) {
                status(entry.snapshot.partnerNetwork == "wifi" ? "WLAN" : entry.snapshot.partnerNetwork == "cellular" ? "Mobilfunk" : "Offline", symbol: entry.snapshot.partnerNetwork == "wifi" ? "wifi" : "antenna.radiowaves.left.and.right")
                status(MotionPresentation.title(entry.snapshot.partnerMotion ?? "Unbekannt"), symbol: motionSymbol)
            }
            WidgetStand(date: entry.snapshot.partnerLastSeen?.rjDate, now: entry.date, tint: .white)
        }
    }

    private func status(_ value: String, symbol: String) -> some View {
        Label(value, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.88))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.white.opacity(0.10), in: Capsule())
    }

    private var motionSymbol: String {
        switch entry.snapshot.partnerMotion {
        case "Auto": "car.fill"
        case "Fahrrad": "bicycle"
        case "Laufen": "figure.run"
        case "Zu Fuß": "figure.walk"
        default: "figure.stand"
        }
    }
}

struct ConnectionLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:ConnectionActivityAttributes.self){context in
            ConnectionLiveCard(context:context)
                .activityBackgroundTint(.black.opacity(0.9)).activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string:RadioLook(context.state).url))
        } dynamicIsland:{context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading){Label(context.attributes.partnerName,systemImage:"heart.fill").foregroundStyle(.pink).font(.headline).lineLimit(1)}
                DynamicIslandExpandedRegion(.trailing){VStack(alignment:.trailing,spacing:3){if let network=context.state.network{Label(network,systemImage:RadioLook.symbol(network)).font(.caption.bold()).foregroundStyle(.secondary)};if context.attributes.showBattery != false {Label(context.state.battery.map{"\($0) %"} ?? "–",systemImage:"battery.75percent").font(.caption.bold().monospacedDigit())}}}
                DynamicIslandExpandedRegion(.bottom){
                    VStack(alignment:.leading,spacing:12){
                        if let text=RadioLook(context.state).text{Label(text,systemImage:RadioLook(context.state).icon).font(.subheadline.bold()).foregroundStyle(.pink).lineLimit(1)}
                        else if context.attributes.showStatus != false{Text(context.isStale ? "Stand veraltet · App öffnen":context.state.status ?? context.state.motion).font(.subheadline).lineLimit(2)}
                        HStack{if context.attributes.showThoughts != false{Label("\(context.state.myThoughts) · \(context.state.partnerThoughts)",systemImage:"heart.fill").foregroundStyle(.pink)};Spacer();if context.state.radio != nil{Link(destination:URL(string:"rjlove://funk")!){Image(systemName:"antenna.radiowaves.left.and.right")}};Link(destination:URL(string:"rjlove://map")!){Image(systemName:"location.fill")};Link(destination:URL(string:"rjlove://open?target=chat")!){Image(systemName:"bubble.left.fill")}}
                    }.font(.caption)
                }
            } compactLeading:{Image(systemName:context.isStale ? "clock":RadioLook(context.state).icon).foregroundStyle(context.isStale ? .orange:.pink)}
              compactTrailing:{if RadioLook(context.state).speaking{Text(context.state.radio == "talking" ? "Du":"Live").font(.caption.bold()).foregroundStyle(.pink)}else if context.attributes.showBattery != false{Text(context.state.battery.map{"\($0)%"} ?? "–").font(.caption.bold().monospacedDigit())}else{Text("Wir").font(.caption.bold())}}
              minimal:{Image(systemName:context.isStale ? "clock":RadioLook(context.state).icon).foregroundStyle(context.isStale ? .orange:.pink)}
              .widgetURL(URL(string:RadioLook(context.state).url)).keylineTint(.pink)
        }
    }
}
/// Words and symbols for the radio inside the one shared Live Activity.
private struct RadioLook {
    let radio:String?
    init(_ state:ConnectionActivityAttributes.ContentState){radio=state.radio}
    var speaking:Bool{radio=="talking" || radio=="listening"}
    var icon:String{speaking ? "waveform":radio==nil ? "heart.fill":"antenna.radiowaves.left.and.right"}
    var text:String?{switch radio{case "talking":"Du sprichst";case "listening":"Spricht gerade";case "ready":"Auf Empfang";case "alone":"Hat den Live-Funk aus";default:nil}}
    var url:String{radio==nil ? "rjlove://partner":"rjlove://funk"}
    static func symbol(_ network:String)->String{switch network{case "WLAN":"wifi";case "Offline":"wifi.slash";case "LAN":"cable.connector";default:"antenna.radiowaves.left.and.right"}}
}
private struct ConnectionLiveCard:View {
    let context:ActivityViewContext<ConnectionActivityAttributes>
    private var quiet:Bool{(context.state.quietUntil ?? .distantPast) > .now}
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack(spacing:12){Image(systemName:quiet ? "moon.zzz.fill":"heart.fill").font(.title2).foregroundStyle(.pink).frame(width:42,height:42).background(.pink.opacity(0.16),in:Circle());VStack(alignment:.leading,spacing:4){Text(context.attributes.partnerName).font(.headline).lineLimit(1);if context.attributes.showStatus != false{Text(context.isStale ? "Stand veraltet":quiet ? "Ruhezeit":context.state.status ?? context.state.motion).font(.caption).foregroundStyle(.secondary).lineLimit(2)}
                if let text=RadioLook(context.state).text{Label(text,systemImage:RadioLook(context.state).icon).font(.caption.bold()).foregroundStyle(.pink).lineLimit(1)}};Spacer()
                if let network=context.state.network{VStack(spacing:4){Image(systemName:RadioLook.symbol(network)).foregroundStyle(network=="Offline" ? .orange:.cyan);Text(network).font(.caption.bold())}}
                if context.attributes.showBattery != false,let value=context.state.battery{VStack(spacing:4){Image(systemName:value<=15 ? "battery.25percent":"battery.75percent").foregroundStyle(value<=15 ? .orange:.green);Text("\(value) %").font(.caption.bold().monospacedDigit())}}}
            HStack{
                if context.attributes.showThoughts != false{Label("Du \(context.state.myThoughts) · Schatzi \(context.state.partnerThoughts)",systemImage:"heart.fill").font(.caption).foregroundStyle(.pink)}
                Spacer()
                if context.state.radio != nil{Link(destination:URL(string:"rjlove://funk")!){Image(systemName:"antenna.radiowaves.left.and.right")}.accessibilityLabel("Funk öffnen")}
                Link(destination:URL(string:"rjlove://map")!){Image(systemName:"location.fill")}.accessibilityLabel("Partnerkarte öffnen")
                Link(destination:URL(string:"rjlove://open?target=chat")!){Image(systemName:"bubble.left.fill")}.accessibilityLabel("Chat öffnen")
                if context.attributes.showQuickAction != false{Link(destination:URL(string:"rjlove://record-fart")!){Image(systemName:"cloud.fill")}.accessibilityLabel("Duftpost aufnehmen")}
            }.buttonStyle(.bordered).font(.caption)
            if context.state.lastUpdate > Date(timeIntervalSince1970:1){Text("Stand \(context.state.lastUpdate,style:.relative)").font(.caption2).foregroundStyle(.secondary)}
        }.padding(16)
    }
}

struct RJLoveAlarmLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<RJLoveAlarmMetadata>.self) { context in
            VStack(spacing: 12) {
                HStack {
                    Image(systemName: "alarm.waves.left.and.right.fill")
                        .font(.title2)
                        .foregroundStyle(.pink)
                    VStack(alignment: .leading) {
                        Text(metadata(context).title).font(.headline).lineLimit(2)
                        Text("Von \(metadata(context).senderName)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    alarmTime(context).font(.title3.bold().monospacedDigit())
                }
                Button(intent: StopLoveAlarmIntent(alarmID: context.state.alarmID.uuidString)) {
                    Label("Weckruf stoppen", systemImage: "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
            }
            .padding(16)
            .overlay(alignment:.bottomTrailing) {
                Link(destination:URL(string:"rjlove://record-fart")!) { Image(systemName:"cloud.fill").padding(10) }.accessibilityLabel("Notfallfurz aufnehmen").padding(.trailing,8)
            }
            .activityBackgroundTint(.black.opacity(0.78))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "alarm.fill").foregroundStyle(.pink)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    alarmTime(context).font(.headline.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(metadata(context).title).font(.caption).lineLimit(2)
                }
            } compactLeading: {
                Image(systemName: "heart.fill").foregroundStyle(.pink)
            } compactTrailing: {
                alarmTime(context).font(.caption.bold().monospacedDigit())
            } minimal: {
                Image(systemName: "alarm.fill").foregroundStyle(.pink)
            }
            .keylineTint(.pink)
        }
    }

    @ViewBuilder
    private func alarmTime(_ context: ActivityViewContext<AlarmAttributes<RJLoveAlarmMetadata>>) -> some View {
        switch context.state.mode {
        case .countdown(let countdown):
            Text(timerInterval: Date.now...max(countdown.fireDate, Date.now), countsDown: true, showsHours: true)
        case .paused(let paused):
            Text(Duration.seconds(max(0, paused.totalCountdownDuration - paused.previouslyElapsedDuration)), format: .time(pattern: .minuteSecond))
        case .alert:
            Text("Jetzt")
        @unknown default:
            Text("–")
        }
    }

    private func metadata(_ context: ActivityViewContext<AlarmAttributes<RJLoveAlarmMetadata>>) -> RJLoveAlarmMetadata {
        context.attributes.metadata ?? RJLoveAlarmMetadata(
            commandID: context.state.alarmID.uuidString,
            title: "Schatzi möchte dich wecken 💗",
            senderName: "Schatzi"
        )
    }
}

@main
struct RJLoveWidgetBundle: WidgetBundle {
    var body: some Widget {
        LoveNoteWidgets().body
        RJLoveThoughtWidget()
        RJLoveStatusWidget()
        RJLoveHealthWidget()
        RJLoveCountdownWidget()
        RJLovePersonalCountdownWidget()
        RJLoveLockWidget()
        RJLoveFartQuickWidget()
        CoupleExtrasWidgets().body
        FartRecordingLiveWidget()
        DriveLiveWidget()
        RJLoveLiveWidgets().body
    }
}
