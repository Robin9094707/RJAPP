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
                if !service.notes.isEmpty {
                    Text("Eure kleinen Werke").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(service.notes) { note in
                            Button { opened = note } label: { LoveNoteTile(note: note, mine: note.senderID == app.me?.id) }.buttonStyle(.lovePress)
                                .contextMenu { if note.senderID == app.me?.id { Button("Löschen", systemImage: "trash", role: .destructive) { Task { await service.delete(note, app: app) } } } }
                        }
                    }
                }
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
private struct LoveNoteImage: View {
    @Environment(AppState.self) private var app
    let note: LoveNote
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let signal = note.signal, !signal.isEmpty, !note.hasImage { LovePalette.blush.opacity(0.35); Text(signal).font(.system(size: 64)) }
            else if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { LoveSurface.card; ProgressView() }
        }.task(id: note.id) { image = await LoveNotesService.shared.image(note, api: app.api) }
    }
}
private struct LoveNoteTile: View {
    let note: LoveNote, mine: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Color.clear.aspectRatio(1, contentMode: .fit).overlay { LoveNoteImage(note: note) }.clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(alignment: .topTrailing) { if !mine, note.seenAt == nil { Circle().fill(LovePalette.pink).frame(width: 12, height: 12).padding(10) } }
            HStack(spacing: 4) {
                Text(mine ? "Von dir" : note.senderName).font(.caption.weight(.semibold)).foregroundStyle(.primary)
                if mine, note.seenAt != nil { Image(systemName: "eye.fill").font(.caption2).foregroundStyle(LovePalette.pink).accessibilityLabel("Gesehen") }
                Spacer(minLength: 0)
                if let date = note.createdAt.rjDate { Text(date.formatted(.relative(presentation: .named, unitsStyle: .narrow))).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
    }
}
private struct LoveNoteDetail: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let note: LoveNote
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Color.clear.aspectRatio(1, contentMode: .fit).overlay { LoveNoteImage(note: note) }.clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                if let caption = note.caption, !caption.isEmpty { Text(caption).font(.system(.title3, design: .rounded, weight: .semibold)).multilineTextAlignment(.center) }
                if let date = note.createdAt.rjDate { Text(date.formatted(date: .complete, time: .shortened)).font(.footnote).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
            }.padding(18).background(LoveBackground()).navigationTitle(note.senderID == app.me?.id ? "Von dir" : "Von \(note.senderName)").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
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
                    PhotosPicker(selection: $picked, matching: .images) { Image(systemName: "photo") }.buttonStyle(.bordered).accessibilityLabel("Foto wählen")
                    Button { canvas.undoManager?.undo() } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(.bordered).accessibilityLabel("Rückgängig")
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

struct LoveNotesHomeCard: View {
    @Environment(AppState.self) private var app
    @State private var service = LoveNotesService.shared
    @State private var composing = false
    var compact = false
    private var newest: LoveNote? { service.notes.first { $0.senderID != app.me?.id } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink { LoveNotesView() } label: {
                HStack(spacing: 14) {
                    if let newest { LoveNoteImage(note: newest).frame(width: compact ? 48 : 92, height: compact ? 48 : 92).clipShape(RoundedRectangle(cornerRadius: compact ? 14 : 20, style: .continuous)) }
                    else { LoveIcon(symbol: "paintbrush.pointed.fill", tint: LovePalette.pink, size: compact ? 40 : 52) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Von Herz zu Herz").font(.headline).foregroundStyle(.primary)
                        Text(newest.map { ($0.caption?.isEmpty == false ? "„\($0.caption!)“ · " : "") + "von \($0.senderName)" } ?? "Male etwas für \(app.partner?.displayName ?? "Schatzi")").font(.subheadline).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !compact { Button { composing = true } label: { Label("Etwas malen", systemImage: "paintbrush.pointed.fill").frame(maxWidth: .infinity) }.buttonStyle(.bordered).tint(LovePalette.pink) }
        }.loveCard().sheet(isPresented: $composing) { LoveNoteEditor() }
        .onReceive(NotificationCenter.default.publisher(for: .rjLoveNoteArrived)) { _ in Task { await service.refresh(app: app) } }
    }
}
