import SwiftUI
import UIKit
import WidgetKit

/// Transparent and tinted home screens keep only the opacity of every colour. A solid button
/// would swallow its own symbol there, so these pieces turn into a light layer of glass instead.
struct WidgetFill<S: Shape>: ViewModifier {
    @Environment(\.widgetRenderingMode) private var mode
    let color: Color, shape: S
    func body(content: Content) -> some View {
        if mode == .fullColor { content.foregroundStyle(.white).background(color.gradient, in: shape) }
        else { content.foregroundStyle(.primary).widgetAccentable().background(.primary.opacity(0.16), in: shape) }
    }
}
/// Grey side notes fade away on glass, so they stay stronger there.
struct WidgetNote: ViewModifier {
    @Environment(\.widgetRenderingMode) private var mode
    func body(content: Content) -> some View { if mode == .fullColor { content.foregroundStyle(.secondary) } else { content.foregroundStyle(.primary.opacity(0.85)) } }
}
extension View {
    func widgetNote() -> some View { modifier(WidgetNote()) }
    func widgetFill<S: Shape>(_ color: Color, in shape: S) -> some View { modifier(WidgetFill(color: color, shape: shape)) }
}
/// Emoji drawn as a picture: as text, a tinted home screen shows them as plain blobs.
struct WidgetEmoji: View {
    @Environment(\.widgetRenderingMode) private var mode
    let emoji: String
    let size: CGFloat
    init(_ emoji: String, size: CGFloat) { self.emoji = emoji; self.size = size }
    var body: some View {
        if mode == .fullColor { Text(emoji).font(.system(size: size)).minimumScaleFactor(0.5) }
        else { Image(uiImage: Self.picture(emoji, size)).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit().frame(maxWidth: size * 1.25 * CGFloat(max(1, emoji.count)), maxHeight: size * 1.25).accessibilityLabel(emoji) }
    }
    private static func picture(_ emoji: String, _ size: CGFloat) -> UIImage {
        let text = emoji as NSString, attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size)]
        let box = text.size(withAttributes: attributes)
        let format = UIGraphicsImageRendererFormat(); format.scale = 3; format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: max(1, ceil(box.width)), height: max(1, ceil(box.height))), format: format).image { _ in text.draw(at: .zero, withAttributes: attributes) }
    }
}
