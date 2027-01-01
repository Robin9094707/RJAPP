import SwiftUI

extension AppState {
    /// Ends the own running quiet time for this once (`nil`) or gives it another end. The plans stay as they are.
    func changeQuiet(until: Date?) async -> Bool {
        do {
            if features?.quietEnabled == true {
                _ = try await api.execute(try api.request(path: "/v1/quiet", method: "POST", body: JSONEncoder().encode(["until": until?.rjISO8601 ?? ""])), as: EmptyResponse.self)
            } else {
                // Servers before 13.0.3 only know the quiet time that belongs to the status, eight hours at most.
                try await postWords(myStatus?.visibleStatus ?? "", expires: myStatus?.statusExpiresAt ?? "", rest: until.map { min($0, .now.addingTimeInterval(28800)).rjISO8601 } ?? "")
            }
            _ = await syncNow(showErrors: false)
            Haptics.success(); return true
        } catch { alert = AppAlert(title: "Ruhezeit nicht geändert", message: error.localizedDescription); return false }
    }
    /// Only the words of the status. A running quiet time and a radio break stay untouched.
    func shareWords(_ words: String, hours: Int) async -> Bool {
        do {
            let longest = features?.avatarEnabled == true ? 24 : 8
            try await postWords(words, expires: hours > 0 && !words.isEmpty ? Date.now.addingTimeInterval(Double(min(longest, hours)) * 3600).rjISO8601 : "", rest: myStatus?.isQuiet == true ? myStatus?.dndUntil ?? "" : "")
            statusMessage = words
            _ = await syncNow(showErrors: false)
            Haptics.success(); return true
        } catch { alert = AppAlert(title: "Status nicht geteilt", message: error.localizedDescription); return false }
    }
    private func postWords(_ words: String, expires: String, rest: String) async throws {
        _ = try await api.execute(try api.request(path: "/v1/status", method: "POST", body: JSONEncoder().encode(["status_message": String(words.prefix(120)), "status_expires_at": expires, "dnd_until": rest])), as: EmptyResponse.self)
    }
}

enum CalmText {
    static func clock(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(date) || date.timeIntervalSinceNow < 43200 ? time : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
    static func left(_ date: Date) -> String {
        let minutes = max(1, Int((date.timeIntervalSinceNow / 60).rounded(.up)))
        return minutes < 60 ? "noch \(minutes) Min." : minutes % 60 == 0 ? "noch \(minutes / 60) Std." : "noch \(minutes / 60) Std. \(minutes % 60) Min."
    }
}

/// Under the name: who has quiet time or a Focus right now. Not there at all when nobody has.
struct ChatCalmLine: View {
    let write: () -> Void
    @Environment(AppState.self) private var app
    @State private var showing = false
    @State private var notices = NoticeCenter.shared
    @State private var noting = false
    var body: some View {
        TimelineView(.everyMinute) { _ in
            let note = notices.mine.flatMap { $0.done ? nil : $0 }
            // Side by side as long as there is room, otherwise the note gets its own line.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) { calm; noted(note) }
                VStack(spacing: 6) { calm; noted(note) }
            }.animation(.spring(duration: 0.45, bounce: 0.2), value: note)
        }
        .sheet(isPresented: $showing) { CalmSheet(write: write) }
        .sheet(isPresented: $noting) { NoticeSheet() }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("--chat-show=calm") { try? await Task.sleep(for: .seconds(1)); showing = true } }
        .task { if ProcessInfo.processInfo.arguments.contains("--chat-show=notice-edit") { notices.preview(theirs: false, app); try? await Task.sleep(for: .seconds(1)); noting = true } }
        #endif
    }
    @ViewBuilder private func noted(_ note: ChatNotice?) -> some View { if let note { NoticeChip(note: note) { noting = true } } }
    private var calm: some View {
        Group {
            let theirs = app.partner?.presence, mine = app.myStatus?.rest, focus = theirs?.focused == true, both = mine != nil && (theirs?.rest != nil || focus)
            HStack(spacing: 7) {
                if theirs?.rest != nil || focus {
                    chip(name: app.partner?.displayName ?? "Schatzi", own: false, symbol: theirs?.rest != nil ? "moon.zzz.fill" : "moon.fill",
                         text: theirs?.rest.map { (both ? "Ruhe" : "Hat Ruhe") + " bis " + CalmText.clock($0.until) + (focus ? " · Fokus" : "") } ?? (both ? "Fokus" : "Hat den Fokus an"), id: "calm-partner")
                }
                if let mine { chip(name: app.me?.displayName ?? "Du", own: true, symbol: "moon.zzz.fill", text: (both ? "Ruhe" : "Deine Ruhe") + " bis " + CalmText.clock(mine.until), id: "calm-mine") }
            }
            .animation(.spring(duration: 0.45, bounce: 0.2), value: [theirs?.rest?.until, mine?.until]).animation(.spring(duration: 0.45, bounce: 0.2), value: focus)
        }
    }
    private func chip(name: String, own: Bool, symbol: String, text: String, id: String) -> some View {
        Button { Haptics.impact(.soft); showing = true } label: {
            HStack(spacing: 6) {
                PartnerAvatar(name: name, size: 20, mine: own)
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(LinearGradient(colors: [LovePalette.violet, LovePalette.blue], startPoint: .top, endPoint: .bottom))
                Text(text).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75).contentTransition(.numericText())
            }.padding(.leading, 5).padding(.trailing, 11).padding(.vertical, 5).contentShape(Capsule())
        }
        .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge).glassEffect(.regular.tint(LovePalette.violet.opacity(0.10)).interactive(), in: Capsule())
        .transition(.scale(scale: 0.7).combined(with: .opacity))
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel(own ? text : "\(name): \(text)").accessibilityHint("Zeigt mehr und lässt deine Ruhezeit ändern").accessibilityIdentifier(id)
    }
}

/// Everything about quiet time and Focus of both, on one calm page.
struct CalmSheet: View {
    let write: () -> Void
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 14) { theirs; CalmMineCard { dismiss() }; NoticeRow(); CalmFocusCard(); CalmReachCard() }.padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 24) }
                .scrollIndicators(.hidden).background(LoveBackground()).navigationTitle("Ruhe & Fokus").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }.presentationDetents([.fraction(0.72), .large]).presentationDragIndicator(.visible)
    }
    @ViewBuilder private var theirs: some View {
        let presence = app.partner?.presence, rest = presence?.rest, focus = presence?.focused == true
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                PartnerAvatar(name: name, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(rest != nil ? "\(name) hat gerade Ruhe" : focus ? "\(name) hat den Fokus an" : "\(name) ist erreichbar").font(.headline)
                    if let rest { Text("Bis \(CalmText.clock(rest.until)) Uhr · \(CalmText.left(rest.until))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                    else { Text(focus ? "Direkt am iPhone eingeschaltet" : "Keine Ruhezeit, kein Fokus gemeldet").font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            if let label = rest?.label, !label.isEmpty, label != "Ruhezeit", label != presence?.visibleStatus { Text("„\(label)“").font(.subheadline) }
            if rest != nil, focus { Label("Auch der iPhone-Fokus ist an", systemImage: "moon.fill").font(.subheadline.weight(.medium)).foregroundStyle(LovePalette.violet) }
            if rest != nil || focus {
                Text(rest != nil ? "Deine Nachrichten warten leise im Chat. Ist es dringend, schreib sie als „Wichtig“." : "Welcher Fokus es ist, verrät iOS nicht. Ist es dringend, schreib als „Wichtig“.").font(.footnote).foregroundStyle(.secondary)
                Button { dismiss(); write() } label: { Label("Wichtig schreiben", systemImage: "exclamationmark.bubble.fill").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 3) }.buttonStyle(.glass).controlSize(.regular).accessibilityIdentifier("calm-urgent")
            }
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
    }
}

/// The own quiet time: end it for today, move its end, or start one.
struct CalmMineCard: View {
    var left: () -> Void = {}
    @Environment(AppState.self) private var app
    @State private var end = Date.now
    @State private var saving = false
    private var rest: PresencePayload.Rest? { app.myStatus?.rest }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                LoveIcon(symbol: "moon.zzz.fill", tint: LovePalette.violet, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(rest == nil ? "Deine Ruhe ist aus" : "Deine Ruhe ist an").font(.headline)
                    Text(rest.map { "Bis \(CalmText.clock($0.until)) Uhr · \(CalmText.left($0.until))" } ?? "Mitteilungen kommen dann ohne Ton").font(.subheadline).foregroundStyle(.secondary).monospacedDigit().contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                if saving { ProgressView() }
            }
            if let rest {
                Button { change(nil) } label: { Label("Für heute ausschalten", systemImage: "bell.fill").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 4) }.buttonStyle(.glassProminent).tint(LovePalette.violet).accessibilityIdentifier("calm-off")
                HStack {
                    Text("Endet um").font(.subheadline); Spacer()
                    DatePicker("Endet um", selection: $end, displayedComponents: .hourAndMinute).labelsHidden().accessibilityIdentifier("calm-end")
                    if abs(next(end).timeIntervalSince(rest.until)) >= 60 { Button("Übernehmen") { change(next(end)) }.font(.subheadline.weight(.semibold)).buttonStyle(.glass).tint(LovePalette.violet).transition(.scale(scale: 0.8).combined(with: .opacity)).accessibilityIdentifier("calm-apply") }
                }.animation(.spring(duration: 0.3), value: end)
                Text("Das gilt nur für dieses Mal. Feste Ruhezeiten beginnen beim nächsten Mal wieder wie gewohnt.").font(.footnote).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) { start("30 Min", 0.5); start("1 Std", 1); start("2 Std", 2); start("8 Std", 8) }
            }
            Divider()
            Button { left(); app.showingStatus = false; app.open(.setting(.delivery)) } label: { HStack { Text("Feste Ruhezeiten bearbeiten").font(.subheadline); Spacer(); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityIdentifier("calm-plans")
        }
        .disabled(saving).frame(maxWidth: .infinity, alignment: .leading).loveCard()
        .animation(.spring(duration: 0.4, bounce: 0.1), value: rest?.until)
        .onAppear { if let rest { end = rest.until } }.onChange(of: rest?.until) { _, new in if let new { end = new } }
    }
    private func start(_ title: String, _ hours: Double) -> some View {
        Button { change(.now.addingTimeInterval(hours * 3600)) } label: { Text(title).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10).background(LovePalette.violet.opacity(0.12), in: Capsule()).foregroundStyle(LovePalette.violet) }.buttonStyle(.lovePress).accessibilityIdentifier("calm-start")
    }
    /// The picker only knows a time of day: meant is the next one.
    private func next(_ time: Date) -> Date {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        return Calendar.current.nextDate(after: .now, matching: parts, matchingPolicy: .nextTime) ?? time
    }
    private func change(_ until: Date?) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { app.myStatus?.quiet = until.map { .init(label: "", until: $0.rjISO8601) }; app.myStatus?.dndUntil = nil; return }
        #endif
        saving = true; Task { _ = await app.changeQuiet(until: until); saving = false }
    }
}

/// The Focus of this iPhone and whether the other one may see it.
struct CalmFocusCard: View {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    @ObservedObject private var focus = FocusService.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { focus.sharing }, set: { focus.sharing = $0; app.queuePresenceUpload(force: true) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Meinen iPhone-Fokus zeigen").font(.subheadline.weight(.medium))
                    Text(!focus.sharing ? "\(app.partner?.displayName ?? "Schatzi") sieht deinen Fokus nicht." : focus.allowed ? (focus.focused == true ? "Er ist gerade an und wird gezeigt." : "Gerade ist keiner an.") : "Dafür fehlt noch die Erlaubnis von iOS.").font(.footnote).foregroundStyle(.secondary)
                }
            }.tint(.green).accessibilityIdentifier("calm-focus-share")
            if focus.sharing, !focus.allowed {
                Button(focus.status == .notDetermined ? "Erlauben" : "In iOS öffnen") {
                    if focus.status == .notDetermined { Task { await focus.request(); app.queuePresenceUpload(force: true) } } else if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }.font(.subheadline.weight(.semibold)).buttonStyle(.glass)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
    }
}

/// Which messages get through while a Focus is on.
struct ReachPicker: View {
    @Binding var all: Bool
    var body: some View {
        Picker("Bei Fokus durchlassen", selection: $all) { Text("Nur Wichtiges").tag(false); Text("Alle Nachrichten").tag(true) }.pickerStyle(.segmented)
    }
    static func words(_ all: Bool) -> String {
        all ? "Jede Nachricht kommt als dringlich, auch bei „Nicht stören“. In iOS muss dafür „Dringliche Mitteilungen“ an sein. Deine Ruhezeiten bleiben still."
            : "Bei Fokus bleibt es ruhig. Nur Weckrufe und als wichtig markierte Nachrichten kommen durch."
    }
}

struct CalmReachCard: View {
    @Environment(AppState.self) private var app
    @State private var settings: ExternalPushSettings?
    @State private var problem: String?
    var body: some View {
        VStack(spacing: 0) {  // an empty Group would never appear and so never load
            if let settings, settings.provider == "apns", let all = settings.breakFocus {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Was kommt durch, wenn dein Fokus an ist?").font(.subheadline.weight(.medium))
                    ReachPicker(all: Binding(get: { all }, set: choose)).accessibilityIdentifier("calm-reach")
                    Text(problem ?? ReachPicker.words(all)).font(.footnote).foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red)).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).loveCard().transition(.opacity)
            }
        }.task { if let loaded = try? await app.api.externalPushStatus().settings { withAnimation(.easeOut(duration: 0.2)) { settings = loaded } } }
    }
    private func choose(_ all: Bool) {
        guard let old = settings, old.breakFocus != all else { return }
        var next = old; next.breakFocus = all; settings = next; problem = nil; Haptics.impact(.soft)
        Task {
            do { settings = try await app.api.saveExternalPush(next).settings }
            catch { settings = old; problem = error.localizedDescription }
        }
    }
}

/// Beside the name in the chat: the own status, one touch away.
struct ChatStatusButton: View {
    let open: () -> Void
    @Environment(AppState.self) private var app
    private var words: String? { app.myStatus?.ownWords }
    private var emoji: String? { words?.first.flatMap { $0.unicodeScalars.first?.properties.isEmojiPresentation == true ? String($0) : nil } }
    var body: some View {
        Button { Haptics.impact(.soft); open() } label: {
            Group {
                if let emoji { Text(emoji).font(.system(size: 18)) }
                else { Image(systemName: words == nil ? "plus.bubble" : "text.bubble.fill").font(.system(size: 15, weight: .medium)).foregroundStyle(words == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(LovePalette.pink)) }
            }.frame(width: 36, height: 36).contentShape(Circle().inset(by: -6))
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).animation(.spring(duration: 0.35, bounce: 0.3), value: words)
        .accessibilityLabel(words.map { "Dein Status: \($0)" } ?? "Status setzen").accessibilityIdentifier("chat-my-status")
    }
}

/// Set the status in one touch: pick a line, done. Own words, duration and quiet time are right there as well.
struct QuickStatusSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rjlove.status-hours") private var hours = 8
    @State private var text = ""
    @State private var sending: String?
    @State private var recent = UserDefaults.standard.stringArray(forKey: "rjlove.status-recent") ?? []
    @FocusState private var typing: Bool
    private static let ideas = ["😴 Schlafe gerade", "💼 Bin bei der Arbeit", "🚗 Bin unterwegs", "💗 Denke an dich", "🤗 Brauche Nähe", "🎮 Bin am Spielen", "🍽️ Esse gerade", "🔋 Akku fast leer"]
    private var lines: [String] { let own = recent.filter { !Self.ideas.contains($0) }.prefix(4); return Array(own) + Self.ideas }
    private var clean: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .bottom, spacing: 10) {
                        PartnerAvatar(name: app.me?.displayName ?? "Du", size: 44, mine: true)
                        HStack(alignment: .bottom, spacing: 4) {
                            TextField("Was ist gerade los?", text: $text, axis: .vertical).lineLimit(1...3).focused($typing).submitLabel(.done).padding(.leading, 15).padding(.vertical, 11).accessibilityIdentifier("quick-status-text")
                                .onChange(of: text) { _, new in if new.contains("\n") { text = new.replacingOccurrences(of: "\n", with: ""); share(clean) } else if new.count > 120 { text = String(new.prefix(120)) } }
                            Button { share(clean) } label: { Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34).background(LovePalette.pink.gradient, in: Circle()).padding(5) }
                                .buttonStyle(.plain).opacity(clean.isEmpty || clean == app.myStatus?.ownWords ? 0.35 : 1).disabled(clean.isEmpty || clean == app.myStatus?.ownWords).accessibilityLabel("Status teilen").accessibilityIdentifier("quick-status-share")
                        }.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    Picker("Wie lange", selection: $hours) { ForEach(app.features?.avatarEnabled == true ? [1, 4, 8, 24, 0] : [1, 4, 8, 0], id: \.self) { Text($0 == 0 ? "Offen" : "\($0) Std").tag($0) } }.pickerStyle(.segmented)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Ein Tipp genügt").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) { ForEach(lines, id: \.self) { line($0) } }
                    }
                    if app.myStatus?.ownWords != nil { Button("Status entfernen", role: .destructive) { share("") }.font(.subheadline).frame(maxWidth: .infinity).accessibilityIdentifier("quick-status-clear") }
                    NoticeRow()
                    CalmMineCard { dismiss() }
                    NavigationLink { StatusEditorView() } label: { HStack { Text("Mit Funkpause und mehr").font(.subheadline); Spacer(); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }.contentShape(Rectangle()).loveCard() }.buttonStyle(.plain)
                }.padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 28)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively).background(LoveBackground()).navigationTitle("Mein Status").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.fraction(0.72), .large]).presentationDragIndicator(.visible).disabled(sending != nil)
        .onAppear { text = app.myStatus?.ownWords ?? ""; if app.features?.avatarEnabled != true, hours == 24 { hours = 8 } }
    }
    private func line(_ words: String) -> some View {
        let active = app.myStatus?.ownWords == words
        return Button { share(words) } label: {
            HStack(spacing: 6) { Text(words).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 0); if sending == words { ProgressView().controlSize(.small) } else if active { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(LovePalette.pink) } }
                .padding(.horizontal, 13).frame(height: 46).background(active ? AnyShapeStyle(LovePalette.pink.opacity(0.15)) : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }.buttonStyle(.lovePress).accessibilityIdentifier("quick-status-line")
    }
    private func share(_ words: String) {
        guard sending == nil else { return }
        typing = false; sending = words
        Task {
            if await app.shareWords(words, hours: hours) {
                if !words.isEmpty { UserDefaults.standard.set(Array(([words] + recent.filter { $0 != words }).prefix(8)), forKey: "rjlove.status-recent") }
                dismiss()
            }
            sending = nil
        }
    }
}
