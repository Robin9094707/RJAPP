import MapKit
import SwiftUI

/// A map as a picture. A real map inside a scrolling page keeps drawing all the time and makes it stutter.
struct StillMap<Mark: View>: View {
    let latitude: Double, longitude: Double
    var meters: Double = 900
    @ViewBuilder var mark: () -> Mark
    @Environment(\.colorScheme) private var scheme
    @State private var picture: UIImage?
    var body: some View {
        GeometryReader { area in
            ZStack {
                Rectangle().fill(.quaternary)
                // What was drawn here before is there from the first frame on.
                if let picture = picture ?? StillMapCache.latest(latitude, longitude, scheme) { Image(uiImage: picture).resizable().scaledToFill().frame(width: area.size.width, height: area.size.height).clipped().transition(.opacity) }
                mark()
            }
            .task(id: "\(Int(latitude * 2000)),\(Int(longitude * 2000)),\(scheme),\(Int(area.size.width))") { await draw(area.size) }
        }
    }
    private func draw(_ size: CGSize) async {
        guard size.width > 10 else { return }
        let spot = StillMapCache.spot(latitude, longitude, scheme)
        let key = "\(Int(latitude * 2000)),\(Int(longitude * 2000)),\(scheme),\(Int(size.width))x\(Int(size.height))" as NSString
        if let known = StillMapCache.pictures.object(forKey: key) { picture = known; StillMapCache.last = (spot, known); return }
        let options = MKMapSnapshotter.Options(); options.size = size
        options.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), latitudinalMeters: meters, longitudinalMeters: meters)
        options.traitCollection = UITraitCollection { $0.userInterfaceStyle = scheme == .dark ? .dark : .light; $0.displayScale = 3 }
        guard let image = try? await MKMapSnapshotter(options: options).start().image, !Task.isCancelled else { return }
        StillMapCache.pictures.setObject(image, forKey: key); StillMapCache.last = (spot, image); withAnimation(.easeOut(duration: 0.2)) { picture = image }
    }
}
@MainActor private enum StillMapCache {
    static let pictures: NSCache<NSString, UIImage> = { let cache = NSCache<NSString, UIImage>(); cache.countLimit = 6; return cache }()
    static var last: (spot: String, image: UIImage)?
    static func spot(_ latitude: Double, _ longitude: Double, _ scheme: ColorScheme) -> String { "\(Int(latitude * 2000)),\(Int(longitude * 2000)),\(scheme)" }
    static func latest(_ latitude: Double, _ longitude: Double, _ scheme: ColorScheme) -> UIImage? { last?.spot == spot(latitude, longitude, scheme) ? last?.image : nil }
}

/// Lies over the large map while it grows out of the card, until its own streets are loaded.
struct StillMapVeil: View {
    let latitude: Double, longitude: Double
    @Environment(\.colorScheme) private var scheme
    @State private var gone = false
    var body: some View {
        if !gone, let picture = StillMapCache.latest(latitude, longitude, scheme) {
            GeometryReader { area in Image(uiImage: picture).resizable().scaledToFill().frame(width: area.size.width, height: area.size.height).clipped().blur(radius: 6, opaque: true) }
                .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true).transition(.opacity)
                .task { try? await Task.sleep(for: .milliseconds(330)); withAnimation(.easeOut(duration: 0.3)) { gone = true } }
        }
    }
}

/// A small grid that is laid out once. Lazy grids inside a scrolling page measure themselves again and again.
struct EvenGrid<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    let columns: Int
    var spacing: CGFloat = 10
    var rowSpacing: CGFloat = 10
    var alignment = Alignment.center
    @ViewBuilder let cell: (Item) -> Cell
    var body: some View {
        VStack(spacing: rowSpacing) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(items[start..<min(items.count, start + columns)]) { cell($0).frame(maxWidth: .infinity, alignment: alignment) }
                    ForEach(0..<max(0, start + columns - items.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity).frame(height: 0) }
                }
            }
        }
    }
}
