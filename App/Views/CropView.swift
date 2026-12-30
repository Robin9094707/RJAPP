import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Which part of a picture stays, and how it is turned. Measured from 0 to 1 in the turned picture.
struct CropChoice: Equatable, Sendable {
    var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    var turns = 0
    var changesNothing: Bool { turns % 4 == 0 && rect.width > 0.999 && rect.height > 0.999 }
    /// The same part in the picture as it was before turning.
    var original: CGRect {
        var value = rect
        for _ in 0..<(turns % 4) { value = CGRect(x: value.minY, y: 1 - value.maxX, width: value.height, height: value.width) }
        return value
    }
}

enum ImageCropper {
    /// Full resolution, never on the main thread. A picture with a transparent surrounding stays a PNG.
    nonisolated static func cut(_ file: URL, _ choice: CropChoice) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double,
              // This also applies the orientation the camera noted down.
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: max(width, height)] as CFDictionary) else { return nil }
        let part = choice.original, w = CGFloat(image.width), h = CGFloat(image.height)
        let pixels = CGRect(x: part.minX * w, y: part.minY * h, width: part.width * w, height: part.height * h).integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard pixels.width >= 1, pixels.height >= 1, let cut = image.cropping(to: pixels) else { return nil }
        let turned = UIImage(cgImage: cut, scale: 1, orientation: [.up, .right, .down, .left][choice.turns % 4])
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = !transparent(cut)
        return UIGraphicsImageRenderer(size: turned.size, format: format).image { _ in turned.draw(in: CGRect(origin: .zero, size: turned.size)) }
    }
    nonisolated static func save(_ image: UIImage, like file: URL) -> URL? {
        let png = file.pathExtension.lowercased() == "png", target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + (png ? ".png" : ".jpg"))
        guard let data = png ? image.pngData() : image.jpegData(compressionQuality: 0.95), (try? data.write(to: target)) != nil else { return nil }
        return target
    }
    nonisolated private static func transparent(_ image: CGImage) -> Bool { ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) }
}

/// Cuts a picture: drag the corners or edges, move the frame, pinch, turn. `round` is for profile pictures.
struct CropView: View {
    let file: URL
    var round = false
    var note: String? = nil
    var action = "Fertig"
    let done: (CropChoice) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var choice = CropChoice()
    @State private var shape = Shape.free
    @State private var grip: Grip?
    @State private var before = CGRect.zero
    private enum Shape: String, CaseIterable { case free = "Frei", square = "Quadrat", portrait = "3:4", landscape = "4:3", tall = "9:16", wide = "16:9"
        var ratio: CGFloat? { switch self { case .free: nil; case .square: 1; case .portrait: 3 / 4; case .landscape: 4 / 3; case .tall: 9 / 16; case .wide: 16 / 9 } } }
    private struct Grip { var x = 0, y = 0 }
    private var ratio: CGFloat? { round ? 1 : shape.ratio }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                GeometryReader { area in
                    if let image {
                        let scale = min(area.size.width / image.size.width, area.size.height / image.size.height), size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                        ZStack(alignment: .topLeading) { Image(uiImage: image).resizable().frame(width: size.width, height: size.height); mask(size) }
                            .frame(width: size.width, height: size.height).contentShape(Rectangle().inset(by: -24))
                            .gesture(drag(size)).simultaneousGesture(pinch(size))
                            .position(x: area.size.width / 2, y: area.size.height / 2)
                    } else { ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity) }
                }.padding(.horizontal, 24).padding(.top, 12)
                if let note { Text(note).font(.footnote).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center).padding(.horizontal, 24) }
                HStack(spacing: 10) {
                    Button { turn() } label: { Image(systemName: "rotate.right").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Circle()) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel("Um 90 Grad drehen").accessibilityIdentifier("crop-turn")
                    if !round { ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(Shape.allCases, id: \.self) { item in
                        Button { shape = item; withAnimation(.smooth(duration: 0.25)) { fit() }; Haptics.selection() } label: { Text(item.rawValue).font(.subheadline.weight(.semibold)).foregroundStyle(shape == item ? .black : .white).padding(.horizontal, 14).frame(height: 38).background(shape == item ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.14)), in: Capsule()) }.buttonStyle(.plain).accessibilityAddTraits(shape == item ? .isSelected : [])
                    } } }.scrollIndicators(.hidden) } else { Spacer() }
                }.padding(.horizontal, 18).padding(.bottom, 10)
            }
            .background(.black).navigationTitle("Zuschneiden").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(action, systemImage: "checkmark") { done(choice); dismiss() }.disabled(image == nil).accessibilityIdentifier("crop-done") }
            }
        }.preferredColorScheme(.dark)
            .task { image = await Task.detached { [file] in Self.display(file) }.value; fit() }
    }
    /// Sharp enough for the screen and light enough to move without a hitch.
    nonisolated private static func display(_ file: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1800] as CFDictionary).map { UIImage(cgImage: $0) }
    }
    private func mask(_ size: CGSize) -> some View {
        let frame = CGRect(x: choice.rect.minX * size.width, y: choice.rect.minY * size.height, width: choice.rect.width * size.width, height: choice.rect.height * size.height)
        return Canvas { context, _ in
            var outside = Path(CGRect(origin: .zero, size: size)); if round { outside.addEllipse(in: frame) } else { outside.addRect(frame) }
            context.fill(outside, with: .color(.black.opacity(0.58)), style: FillStyle(eoFill: true))
            if grip != nil, !round { for step in 1...2 { let q = CGFloat(step) / 3; var line = Path(); line.move(to: CGPoint(x: frame.minX + frame.width * q, y: frame.minY)); line.addLine(to: CGPoint(x: frame.minX + frame.width * q, y: frame.maxY)); line.move(to: CGPoint(x: frame.minX, y: frame.minY + frame.height * q)); line.addLine(to: CGPoint(x: frame.maxX, y: frame.minY + frame.height * q)); context.stroke(line, with: .color(.white.opacity(0.5)), lineWidth: 0.7) } }
            context.stroke(Path(frame), with: .color(.white.opacity(round ? 0.35 : 0.9)), lineWidth: 1); if round { context.stroke(Path(ellipseIn: frame), with: .color(.white), lineWidth: 1.5) }
            let arm = min(22, frame.width / 3, frame.height / 3)
            for (x, y, dx, dy) in [(frame.minX, frame.minY, 1.0, 1.0), (frame.maxX, frame.minY, -1, 1), (frame.minX, frame.maxY, 1, -1), (frame.maxX, frame.maxY, -1, -1)] {
                var corner = Path(); corner.move(to: CGPoint(x: x, y: y + arm * dy)); corner.addLine(to: CGPoint(x: x, y: y)); corner.addLine(to: CGPoint(x: x + arm * dx, y: y)); context.stroke(corner, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
        }.frame(width: size.width, height: size.height).accessibilityLabel("Ausschnitt").accessibilityAdjustableAction { direction in withAnimation { zoom(direction == .increment ? 1.15 : 1 / 1.15, from: choice.rect) } }
    }

    // MARK: Moving

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1).onChanged { value in
            if grip == nil {
                before = choice.rect; let start = value.startLocation, near: CGFloat = 30
                let left = abs(start.x - before.minX * size.width), right = abs(start.x - before.maxX * size.width), top = abs(start.y - before.minY * size.height), bottom = abs(start.y - before.maxY * size.height)
                var found = Grip(x: min(left, right) < near ? (left < right ? -1 : 1) : 0, y: min(top, bottom) < near ? (top < bottom ? -1 : 1) : 0)
                if ratio != nil, found.x == 0 || found.y == 0 { found = Grip() }  // with a fixed shape only the corners change the size
                grip = found
            }
            guard let grip else { return }
            let dx = value.translation.width / size.width, dy = value.translation.height / size.height
            if grip.x == 0, grip.y == 0 { choice.rect.origin = CGPoint(x: min(1 - before.width, max(0, before.minX + dx)), y: min(1 - before.height, max(0, before.minY + dy))); return }
            resize(grip, dx, dy, size)
        }.onEnded { _ in withAnimation(.easeOut(duration: 0.2)) { grip = nil } }
    }
    private func resize(_ grip: Grip, _ dx: CGFloat, _ dy: CGFloat, _ size: CGSize) {
        let least = CGSize(width: min(1, 48 / size.width), height: min(1, 48 / size.height))
        // The opposite side stays where it is.
        let roomX = grip.x < 0 ? before.maxX : 1 - before.minX, roomY = grip.y < 0 ? before.maxY : 1 - before.minY
        var width = grip.x == 0 ? before.width : min(roomX, max(least.width, before.width + dx * CGFloat(grip.x)))
        var height = grip.y == 0 ? before.height : min(roomY, max(least.height, before.height + dy * CGFloat(grip.y)))
        if let ratio {
            let unit = ratio * size.height / size.width  // width for a height of 1
            width = max(width, height * unit); width = min(width, roomX, roomY * unit); height = width / unit
        }
        choice.rect = CGRect(x: grip.x < 0 ? before.maxX - width : before.minX, y: grip.y < 0 ? before.maxY - height : before.minY, width: width, height: height)
    }
    private func pinch(_ size: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.02).onChanged { value in if pinching == nil { pinching = choice.rect }; if let pinching { zoom(value.magnification, from: pinching) } }.onEnded { _ in pinching = nil }
    }
    @State private var pinching: CGRect?
    private func zoom(_ factor: CGFloat, from start: CGRect) {
        let largest = min(1 / start.width, 1 / start.height), scale = min(largest, max(0.12 / min(start.width, start.height), 1 / factor))
        let width = start.width * scale, height = start.height * scale
        choice.rect = CGRect(x: min(1 - width, max(0, start.midX - width / 2)), y: min(1 - height, max(0, start.midY - height / 2)), width: width, height: height)
    }
    /// The largest frame of the chosen shape, in the middle.
    private func fit() {
        guard let image, let ratio else { choice.rect = CGRect(x: 0, y: 0, width: 1, height: 1); return }
        let unit = ratio * image.size.height / image.size.width, width = min(1, unit), height = width / unit
        choice.rect = CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }
    private func turn() {
        guard let old = image, let bitmap = old.cgImage else { return }
        let turned = UIImage(cgImage: bitmap, scale: 1, orientation: .right), format = UIGraphicsImageRendererFormat(); format.scale = 1
        image = UIGraphicsImageRenderer(size: turned.size, format: format).image { _ in turned.draw(in: CGRect(origin: .zero, size: turned.size)) }
        let part = choice.rect; choice.turns = (choice.turns + 1) % 4
        choice.rect = CGRect(x: 1 - part.maxY, y: part.minX, width: part.height, height: part.width)
        if ratio != nil, !round, shape != .square { fit() }; Haptics.selection()
    }
}
