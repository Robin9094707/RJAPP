import PencilKit
import PhotosUI
import SwiftUI

/// Drawings, pictures and little signs that land on the other iPhone's Home Screen.
struct LoveNotesView: View {
    @Environment(AppState.self) private var app
    @State private var service = LoveNotesService.shared
    @State private var composing = false
    @State private var opened: LoveNote?
    @State private var sent: String?
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Button { composing = true } label: {
                    HStack(spacing: 15) {
                        Image(systemName: "paintbrush.pointed.fill").font(.title)
                        VStack(alignment: .leading, spacing: 3) { Text("Etwas malen").font(.system(.title3, design: .rounded, weight: .bold)); Text("Erscheint auf dem Home-Bildschirm von \(name)").font(.subheadline).opacity(0.9) }
                        Spacer(minLength: 0)
                    }.foregroundStyle(.white).padding(20).background(LovePalette.heart, in: RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous))
                }.buttonStyle(.lovePress).accessibilityIdentifier("notes-draw")
                VStack(alignment: .leading, spacing: 12) {
                    Text("Schnelles Zeichen").font(.headline)
                    HStack(spacing: 8) {
                        ForEach(LoveWidgetLink.signals, id: \.self) { signal in
                            Button { sent = signal; Task { if !(await service.send(app: app, kind: "signal", signal: signal)) { sent = nil } } } label: {
                                Text(signal).font(.system(size: 28)).frame(maxWidth: .infinity, minHeight: 54).background(LoveSurface.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous)).scaleEffect(sent == signal ? 1.12 : 1)
                            }.buttonStyle(.lovePress).disabled(service.sending).accessibilityLabel("\(signal) senden")
                        }
                    }.animation(LoveMotion.snappy, value: sent)
                    if let sent, !service.sending { Text("\(sent) ist unterwegs zu \(name)").font(.footnote).foregroundStyle(.secondary) }
                    if let error = service.error { Text(error).font(.footnote).foregroundStyle(.orange) }
                }
                if app.features?.loveNotesEnabled == false || app.features?.loveNotesEnabled == nil && app.features != nil {
                    Label("Dafür braucht euer Server Version 11.", systemImage: "server.rack").font(.footnote).foregroundStyle(.secondary)
                }
                LoveAlbum { opened = $0 }
                LoveGroup("Auf den Home-Bildschirm") {
                    Text("Halte den Home-Bildschirm gedrückt, tippe auf Bearbeiten, dann auf Widget hinzufügen, und suche RJ Love. „Von Herz zu Herz“ zeigt das neueste Bild und sendet Zeichen, ohne die App zu öffnen.").font(.subheadline).foregroundStyle(.secondary)
                }
            }.padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("Von Herz zu Herz").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $composing) { LoveNoteEditor() }
        .sheet(item: $opened) { note in LoveNoteDetail(note: note) }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--preview") { service.preview() }
            #endif
            if service.composing { service.composing = false; composing = true }
            await service.refresh(app: app); await service.seen(app: app)
        }
        .onReceive(NotificationCenter.default.publisher(for: .rjLoveNoteArrived)) { _ in Task { await service.refresh(app: app); await service.seen(app: app) } }
        .refreshable { await service.refresh(app: app) }
    }
}
/// All the small works, by day and month. Only a few at first; more comes when somebody asks for it.
private struct LoveAlbum: View {
    let open: (LoveNote) -> Void
    @Environment(AppState.self) private var app
    @State private var service = LoveNotesService.shared
    @State private var room = first
    @State private var picking = false
    @State private var picked: Set<String> = []
    @State private var question: Question?
    @State private var working = false
    private enum Question: Identifiable { case picked, clear(LoveNotesService.Whose); var id: String { switch self { case .picked: "picked"; case .clear(let whose): whose.rawValue } } }
    private static let first = 12, step = 30
    private struct Part: Identifiable { let id: String; let title: String; let days: Bool; var notes: [LoveNote] }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var paged: Bool { app.features?.loveNotesPaged == true }
    /// Older servers send everything at once, then the choice is made here.
    private var all: [LoveNote] { paged || service.whose == .all ? service.notes : service.notes.filter { ($0.senderID == app.me?.id) == (service.whose == .mine) } }
    private var left: Int { max(0, (paged ? service.total ?? all.count : all.count) - min(room, all.count)) }
    private func parts(_ notes: [LoveNote]) -> [Part] {
        let calendar = Calendar.current, week = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: .now)) ?? .now
        var result: [Part] = []
        for note in notes {
            let date = note.createdAt.rjDate ?? .now, recent = date >= week
            // By the clock here, not by world time: otherwise an evening would belong to two days.
            let when = calendar.dateComponents([.year, .month, .day], from: date), key = "\(when.year ?? 0)-\(when.month ?? 0)" + (recent ? "-\(when.day ?? 0)" : "")
            if result.last?.id == key { result[result.count - 1].notes.append(note); continue }
            let title = calendar.isDateInToday(date) ? "Heute" : calendar.isDateInYesterday(date) ? "Gestern" : recent ? date.formatted(.dateTime.weekday(.wide).day().month(.wide)) : date.formatted(.dateTime.month(.wide).year())
            result.append(Part(id: key, title: title, days: recent, notes: [note]))
        }
        return result
    }
    var body: some View {
        let all = self.all
        VStack(alignment: .leading, spacing: 14) {
            if !all.isEmpty || service.whose != .all {
                HStack(spacing: 10) {
                    Text("Eure kleinen Werke").font(.headline)
                    if let total = service.total ?? (paged ? nil : all.count), total > 0 { Text("\(total)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary).monospacedDigit() }
                    Spacer(minLength: 0)
                    if working { ProgressView().controlSize(.small) }
                    if picking { Button("Fertig") { withAnimation(.smooth(duration: 0.25)) { picking = false; picked = [] } }.font(.subheadline.weight(.semibold)) } else { options }
                }
                Picker("Von wem", selection: Binding(get: { service.whose }, set: { value in room = Self.first; picked = []; Task { await service.choose(value, app: app) } })) { Text("Alle").tag(LoveNotesService.Whose.all); Text("Von dir").tag(LoveNotesService.Whose.mine); Text("Von \(name)").tag(LoveNotesService.Whose.theirs) }.pickerStyle(.segmented)
            }
            if all.isEmpty, service.whose != .all { if service.loading { ProgressView().frame(maxWidth: .infinity).padding(30) } else { Text("Hier ist noch nichts.").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(24) } }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], alignment: .leading, spacing: 12) {
                ForEach(parts(Array(all.prefix(room)))) { part in
                    Section {
                        ForEach(part.notes) { note in
                            Button { if picking { toggle(note.id) } else { open(note) } } label: { LoveNoteTile(note: note, mine: note.senderID == app.me?.id, day: !part.days, picked: picking ? picked.contains(note.id) : nil) }.buttonStyle(.lovePress)
                                .contextMenu { if !picking { Button("Auswählen", systemImage: "checkmark.circle") { withAnimation(.smooth(duration: 0.25)) { picking = true; picked = [note.id] } }; Button("Löschen", systemImage: "trash", role: .destructive) { picked = [note.id]; question = .picked } } }
                        }
                    } header: { Text(part.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6).accessibilityAddTraits(.isHeader) }
                }
            }
            if picking {
                Button(role: .destructive) { question = .picked } label: { Text(picked.isEmpty ? "Tippe auf Bilder zum Auswählen" : picked.count == 1 ? "1 Werk löschen" : "\(picked.count) Werke löschen").font(.subheadline.weight(.semibold)).monospacedDigit().frame(maxWidth: .infinity).padding(.vertical, 5) }.buttonStyle(.glassProminent).tint(.red).disabled(picked.isEmpty || working).accessibilityIdentifier("album-delete")
            }
            if left > 0 {
                Button { more() } label: { HStack(spacing: 8) { if service.loading { ProgressView().controlSize(.small) }; Text(left > Self.step ? "Ältere anzeigen · noch \(left)" : "Die letzten \(left) anzeigen").font(.subheadline.weight(.semibold)).monospacedDigit() }.frame(maxWidth: .infinity).padding(.vertical, 4) }.buttonStyle(.glass).disabled(service.loading).accessibilityIdentifier("album-more")
            } else if room > Self.first, all.count > Self.first {
                Button("Wieder einklappen") { withAnimation(.smooth(duration: 0.3)) { room = Self.first } }.font(.subheadline).frame(maxWidth: .infinity)
            }
        }
        .alert(title, isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }), presenting: question) { ask in
            Button("Löschen", role: .destructive) { act(ask) }
            Button("Abbrechen", role: .cancel) { if !picking { picked = [] } }
        } message: { _ in Text("Gelöschte Werke verschwinden bei euch beiden und lassen sich nicht zurückholen.") }
    }
    private var title: String { switch question { case .clear(.all): "Den ganzen Verlauf leeren?"; case .clear(.mine): "Alle Werke von dir löschen?"; case .clear(.theirs): "Alle Werke von \(name) löschen?"; default: picked.count == 1 ? "Dieses Werk löschen?" : "\(picked.count) Werke löschen?" } }
    private var options: some View {
        Menu {
            Button("Auswählen", systemImage: "checkmark.circle") { withAnimation(.smooth(duration: 0.25)) { picking = true } }
            if paged {
                Divider()
                Button("Alle von dir löschen", systemImage: "trash", role: .destructive) { question = .clear(.mine) }
                Button("Alle von \(name) löschen", systemImage: "trash", role: .destructive) { question = .clear(.theirs) }
                Button("Verlauf leeren", systemImage: "trash.fill", role: .destructive) { question = .clear(.all) }
            }
        } label: { Image(systemName: "ellipsis").font(.subheadline.weight(.bold)).frame(width: 34, height: 34).contentShape(Circle().inset(by: -5)) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel("Verlauf verwalten").accessibilityIdentifier("album-options")
    }
    private func toggle(_ id: String) { Haptics.selection(); if picked.remove(id) == nil { picked.insert(id) } }
    private func more() {
        let wanted = room + Self.step
        Task { if all.count < wanted { await service.loadMore(app: app) }; withAnimation(.smooth(duration: 0.3)) { room = wanted } }
    }
    private func act(_ ask: Question) {
        let ids = picked; working = true
        Task {
            let done = switch ask { case .picked: await service.delete(ids, app: app); case .clear(let whose): await service.clear(whose, app: app) }
            working = false; if done { withAnimation(.smooth(duration: 0.25)) { picked = []; picking = false } }
        }
    }
}
private struct LoveNoteImage: View {
    @Environment(AppState.self) private var app
    let note: LoveNote
    var small = true
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let signal = note.signal, !signal.isEmpty, !note.hasImage { LovePalette.blush.opacity(0.35); Text(signal).font(.system(size: small ? 44 : 96)) }
            else if let image = image ?? LoveNotesService.shared.known(note) { Image(uiImage: image).resizable().scaledToFill() }
            else { LoveSurface.card; ProgressView() }
        }.task(id: note.id) { image = await LoveNotesService.shared.image(note, api: app.api, small: small) }
    }
}
private struct LoveNoteTile: View {
    let note: LoveNote, mine: Bool
    /// In a month the day is shown, within a day the time.
    var day = false
    var picked: Bool?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear.aspectRatio(1, contentMode: .fit).overlay { LoveNoteImage(note: note) }.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay { if picked == true { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(LovePalette.pink, lineWidth: 3) } }
                .overlay(alignment: .topTrailing) {
                    if let picked { Image(systemName: picked ? "checkmark.circle.fill" : "circle").font(.title3.weight(.semibold)).foregroundStyle(.white, picked ? LovePalette.pink : .black.opacity(0.25)).shadow(radius: 2).padding(7) }
                    else if !mine, note.seenAt == nil { Circle().fill(LovePalette.pink).frame(width: 11, height: 11).padding(9) }
                }
            HStack(spacing: 4) {
                Text(mine ? "Von dir" : note.senderName).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                if mine, note.seenAt != nil { Image(systemName: "eye.fill").font(.caption2).foregroundStyle(LovePalette.pink).accessibilityLabel("Gesehen") }
                Spacer(minLength: 0)
                if let date = note.createdAt.rjDate { Text(day ? date.formatted(.dateTime.day().month(.defaultDigits)) : date.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).fixedSize() }
            }
        }.accessibilityElement(children: .combine).accessibilityAddTraits(picked == true ? .isSelected : [])
    }
}
private struct LoveNoteDetail: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var asking = false
    let note: LoveNote
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Color.clear.aspectRatio(1, contentMode: .fit).overlay { LoveNoteImage(note: note, small: false) }.clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                if let caption = note.caption, !caption.isEmpty { Text(caption).font(.system(.title3, design: .rounded, weight: .semibold)).multilineTextAlignment(.center) }
                if let date = note.createdAt.rjDate { Text(date.formatted(date: .complete, time: .shortened)).font(.footnote).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
            }.padding(18).background(LoveBackground()).navigationTitle(note.senderID == app.me?.id ? "Von dir" : "Von \(note.senderName)").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Löschen", systemImage: "trash", role: .destructive) { asking = true }.accessibilityIdentifier("note-delete") }
                    ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
                }
                .alert("Dieses Werk löschen?", isPresented: $asking) { Button("Löschen", role: .destructive) { Task { if await LoveNotesService.shared.delete([note.id], app: app) { dismiss() } } }; Button("Abbrechen", role: .cancel) {} } message: { Text("Es verschwindet bei euch beiden und lässt sich nicht zurückholen.") }
        }.presentationDetents([.large])
    }
}

/// A square sheet of paper, or a photo to draw on.
struct LoveNoteEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var service = LoveNotesService.shared
    @State private var canvas = PKCanvasView()
    @State private var paper = 0
    @State private var ink = 0
    @State private var width = 9.0
    @State private var erasing = false
    @State private var photo: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var caption = ""
    @State private var empty = true
    @State private var discarding = false
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    static let papers: [UIColor] = [UIColor(red: 1, green: 0.96, blue: 0.94, alpha: 1), .white, UIColor(red: 1, green: 0.85, blue: 0.89, alpha: 1), UIColor(red: 0.84, green: 0.93, blue: 1, alpha: 1), UIColor(red: 0.13, green: 0.10, blue: 0.20, alpha: 1)]
    static let inks: [UIColor] = [UIColor(red: 0.95, green: 0.22, blue: 0.45, alpha: 1), UIColor(red: 0.55, green: 0.33, blue: 0.93, alpha: 1), UIColor(red: 0.13, green: 0.55, blue: 0.95, alpha: 1), UIColor(red: 0.15, green: 0.70, blue: 0.45, alpha: 1), UIColor(red: 1, green: 0.68, blue: 0.15, alpha: 1), UIColor(red: 0.12, green: 0.11, blue: 0.14, alpha: 1), .white]
    private static let papersNames = ["Creme", "Weiß", "Rosa", "Himmel", "Nacht"], inkNames = ["Pink", "Violett", "Blau", "Grün", "Gold", "Schwarz", "Weiß"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                GeometryReader { size in
                    ZStack {
                        if let photo { Image(uiImage: photo).resizable().scaledToFill().frame(width: size.size.width, height: size.size.width).clipped() } else { Color(uiColor: Self.papers[paper]) }
                        DrawingCanvas(canvas: canvas, tool: tool) { empty = canvas.drawing.strokes.isEmpty }
                    }
                }.aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.primary.opacity(0.12)) }.accessibilityIdentifier("draw-canvas")
                HStack(spacing: 9) {
                    ForEach(Self.inks.indices, id: \.self) { index in
                        Button { ink = index; erasing = false; Haptics.selection() } label: {
                            Circle().fill(Color(uiColor: Self.inks[index])).overlay { Circle().strokeBorder(.primary.opacity(0.2)) }.padding(ink == index && !erasing ? 0 : 4).frame(width: 36, height: 36)
                        }.accessibilityLabel(Self.inkNames[index]).accessibilityAddTraits(ink == index && !erasing ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                    Button { erasing.toggle(); Haptics.selection() } label: { Image(systemName: erasing ? "eraser.fill" : "eraser").font(.title3).frame(width: 36, height: 36).foregroundStyle(erasing ? LovePalette.pink : .primary) }.accessibilityLabel("Radierer")
                }.buttonStyle(.plain)
                Slider(value: $width, in: 3...34) { Text("Stiftdicke") } minimumValueLabel: { Circle().frame(width: 5, height: 5) } maximumValueLabel: { Circle().frame(width: 18, height: 18) }.tint(Color(uiColor: Self.inks[ink]))
                HStack(spacing: 10) {
                    ForEach(Self.papers.indices, id: \.self) { index in
                        Button { paper = index; photo = nil; picked = nil } label: { RoundedRectangle(cornerRadius: 9).fill(Color(uiColor: Self.papers[index])).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(photo == nil && paper == index ? LovePalette.pink : .primary.opacity(0.18), lineWidth: photo == nil && paper == index ? 3 : 1) }.frame(width: 34, height: 34) }.buttonStyle(.plain).accessibilityLabel("Papier \(Self.papersNames[index])")
                    }
                    Spacer(minLength: 0)
                    PhotosPicker(selection: $picked, matching: .images) { Image(systemName: "photo") }.buttonStyle(.glass).accessibilityLabel("Foto wählen")
                    Button { canvas.undoManager?.undo() } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(.glass).accessibilityLabel("Rückgängig")
                }
                TextField("Ein paar Worte dazu", text: $caption).padding(12).background(LoveSurface.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).onChange(of: caption) { _, value in if value.count > 140 { caption = String(value.prefix(140)) } }
                if let error = service.error { Text(error).font(.footnote).foregroundStyle(.orange) }
                Spacer(minLength: 0)
                Button { send() } label: { HStack { if service.sending { ProgressView().tint(.white) } else { Image(systemName: "paperplane.fill") }; Text("An \(name) senden") }.frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).disabled(service.sending || empty && photo == nil).accessibilityIdentifier("draw-send")
            }
            .padding(.horizontal, 18).padding(.bottom, 12).background(LoveBackground())
            .navigationTitle("Für \(name)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { if empty && photo == nil { dismiss() } else { discarding = true } } } }
            .confirmationDialog("Bild verwerfen?", isPresented: $discarding, titleVisibility: .visible) { Button("Verwerfen", role: .destructive) { dismiss() }; Button("Weitermalen", role: .cancel) {} }
            .onChange(of: picked) { _, item in Task { if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) { photo = image.preparingThumbnail(of: fitted(image.size)) ?? image } } }
        }.interactiveDismissDisabled().onAppear { service.error = nil }
    }
    private var tool: PKTool { erasing ? PKEraserTool(.bitmap, width: width * 1.6) : PKInkingTool(.pen, color: Self.inks[ink], width: width) }
    private func fitted(_ size: CGSize) -> CGSize { let scale = min(1, 1400 / max(size.width, size.height, 1)); return CGSize(width: size.width * scale, height: size.height * scale) }
    /// 900 points square: sharp on the largest widget and still small enough to arrive quickly.
    private func render() -> Data? {
        let side: CGFloat = 900, format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let bounds = CGRect(origin: .zero, size: canvas.bounds.size), drawing = canvas.drawing
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            Self.papers[paper].setFill(); context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            if let photo { let scale = max(side / photo.size.width, side / photo.size.height), w = photo.size.width * scale, h = photo.size.height * scale; photo.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h)) }
            // PencilKit swaps light and dark ink in dark mode; the picture must look the way it was painted.
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent { drawing.image(from: bounds, scale: side / max(1, bounds.width)).draw(in: CGRect(x: 0, y: 0, width: side, height: side)) }
        }
        for quality in [0.86, 0.7, 0.5, 0.35] { if let data = image.jpegData(compressionQuality: quality), data.count < 420_000 { return data } }
        return image.jpegData(compressionQuality: 0.2)
    }
    private func send() {
        guard let data = render() else { return }
        Task { if await service.send(app: app, kind: photo == nil ? "drawing" : "photo", image: data, caption: caption.trimmingCharacters(in: .whitespacesAndNewlines)) { dismiss() } }
    }
}
private struct DrawingCanvas: UIViewRepresentable {
    let canvas: PKCanvasView, tool: PKTool
    let changed: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(changed) }
    func makeUIView(context: Context) -> PKCanvasView {
        canvas.drawingPolicy = .anyInput; canvas.backgroundColor = .clear; canvas.isOpaque = false; canvas.isScrollEnabled = false
        canvas.overrideUserInterfaceStyle = .light; canvas.delegate = context.coordinator; canvas.tool = tool
        return canvas
    }
    func updateUIView(_ view: PKCanvasView, context: Context) { view.tool = tool; context.coordinator.changed = changed }
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var changed: () -> Void
        init(_ changed: @escaping () -> Void) { self.changed = changed }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { changed() }
    }
}

