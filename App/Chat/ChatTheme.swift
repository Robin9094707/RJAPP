import SwiftUI

struct ChatBackdrop: View {
    let theme: ChatTheme
    var small = false
    @Environment(AppState.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var photo: UIImage?
    var body: some View {
        ZStack {
            Color.chatPage
            switch theme.backdrop {
            case "none": EmptyView()
            case "photo":
                if let photo {
                    GeometryReader { area in Image(uiImage: photo).resizable().scaledToFill().frame(width: area.size.width, height: area.size.height).blur(radius: (theme.blur ?? 0) * 24, opaque: true).clipped() }
                    Color.black.opacity((theme.dim ?? 0.1) + (scheme == .dark ? 0.18 : 0))
                }
            case "hearts": wash([0xFFE3EA, 0xFFD0DC, 0xF7D9F2], [0x2A0F1B, 0x3A1226, 0x241030]); ChatPattern(symbols: ["heart.fill"], tint: scheme == .dark ? .white.opacity(0.055) : Color(chatRGB: 0xE8315F).opacity(0.09), small: small)
            case "stars": wash([0xE4E6FF, 0xD8DCFB, 0xEFE3FA], [0x0B0E2A, 0x141338, 0x24163F]); ChatPattern(symbols: ["star.fill", "sparkle", "moon.stars.fill"], tint: scheme == .dark ? .white.opacity(0.10) : Color(chatRGB: 0x5B6CF0).opacity(0.12), small: small)
            case "clouds": wash([0xCFE8FF, 0xE6F3FF, 0xFFF1E6], [0x0F1E33, 0x16283E, 0x2B2433]); ChatPattern(symbols: ["cloud.fill"], tint: .white.opacity(scheme == .dark ? 0.05 : 0.7), small: small)
            default: mesh
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
            .task(id: theme.assetID) {
                photo = nil
                guard theme.backdrop == "photo", let id = theme.assetID else { return }
                let item = ChatAttachment(assetID: id, kind: .image, mime: "image/jpeg")
                if let file = try? await ChatMedia.shared.file(item, api: app.api) { photo = await ChatMedia.decode(file, pixels: small ? 600 : 1800) }
            }
    }
    private func wash(_ light: [UInt32], _ dark: [UInt32]) -> some View { LinearGradient(colors: (scheme == .dark ? dark : light).map(Color.init(chatRGB:)), startPoint: .topLeading, endPoint: .bottomTrailing) }
    private var mesh: some View {
        let sets: [String: ([UInt32], [UInt32])] = [
            "rose": ([0xFFE9EE, 0xFFD3DE, 0xFBD5EC, 0xFFEFEA], [0x1C0A12, 0x3D1326, 0x2B1130, 0x140810]), "sunset": ([0xFFE6CC, 0xFFC9B8, 0xF9BFD0, 0xE9CDF2], [0x24110C, 0x4A1E1C, 0x3E1531, 0x170C20]),
            "ocean": ([0xDDF4FA, 0xB9E3F5, 0xBFD4F8, 0xE6F7F4], [0x06141C, 0x0B3144, 0x122656, 0x07101E]), "forest": ([0xE4F5E6, 0xC4E8CF, 0xCDEBDD, 0xF3F6DF], [0x07140E, 0x12382A, 0x183522, 0x0B130B]),
            "lavender": ([0xF0E8FF, 0xDCCBFA, 0xE6D5F7, 0xFBEFFA], [0x120C20, 0x2F1F56, 0x3A2150, 0x0F0A18]), "aurora": ([0xD5F5E9, 0xC5DDF9, 0xDCCDF8, 0xD9F6F2], [0x04130F, 0x0E4038, 0x2A1F5C, 0x080A18]),
            "midnight": ([0xDDE1FA, 0xC6CCF4, 0xD5CDF3, 0xEBEDFB], [0x05060F, 0x151A44, 0x221A4A, 0x04050B])]
        let pair = sets[theme.backdrop] ?? sets["rose"]!, c = (scheme == .dark ? pair.1 : pair.0).map(Color.init(chatRGB:))
        return MeshGradient(width: 3, height: 3, points: [[0, 0], [0.55, 0], [1, 0], [0, 0.42], [0.62, 0.55], [1, 0.38], [0, 1], [0.4, 1], [1, 1]], colors: [c[0], c[1], c[0], c[3], c[2], c[1], c[1], c[3], c[2]])
    }
}

private struct ChatPattern: View {
    let symbols: [String]
    let tint: Color
    let small: Bool
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = small ? 34 : 86
            let marks = symbols.map { context.resolve(Text(Image(systemName: $0)).font(.system(size: small ? 11 : 26)).foregroundStyle(tint)) }
            var row = 0, y: CGFloat = step * 0.3
            while y < size.height + step {
                var column = 0, x: CGFloat = row.isMultiple(of: 2) ? step * 0.25 : step * 0.75
                while x < size.width + step {
                    let seed = abs((row * 73 + column * 151) % 97), scale = 0.55 + CGFloat(seed % 10) / 12
                    var copy = context; copy.translateBy(x: x + CGFloat(seed % 17) - 8, y: y + CGFloat(seed % 23) - 11); copy.rotate(by: .degrees(Double(seed % 50) - 25)); copy.scaleBy(x: scale, y: scale)
                    copy.draw(marks[seed % marks.count], at: .zero)
                    x += step; column += 1
                }
                y += step * 0.86; row += 1
            }
        }
    }
}
