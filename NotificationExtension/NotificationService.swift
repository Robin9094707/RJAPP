import Intents
import UIKit
import UserNotifications
import WidgetKit

/// Adds the picture and the face of the sender. Without them, or without a connection, the text arrives as usual.
final class NotificationService: UNNotificationServiceExtension {
    private var handler: ((UNNotificationContent) -> Void)?
    private var content: UNMutableNotificationContent?
    private var download: URLSessionDownloadTask?
    /// iOS may end this extension as soon as the message is shown. The confirmation has to be out before that.
    private var confirming = false, ready = false

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else { contentHandler(request.content); return }
        self.content = content; handler = contentHandler
        // "Zugestellt" appears for the other person although RJ Love is closed here.
        if let link = content.userInfo["rj_delivered"] as? String, let url = URL(string: link), url.scheme == "https" {
            var call = URLRequest(url: url, timeoutInterval: 12); call.httpMethod = "POST"; call.setValue("application/json", forHTTPHeaderField: "Content-Type")
            confirming = true
            let confirm = call
            Task { @MainActor [weak self] in
                // Messages still arrive after the app was closed. The battery comes along with them.
                var call = confirm; call.httpBody = PowerNote.body()
                URLSession.shared.dataTask(with: call) { [weak self] _, _, _ in DispatchQueue.main.async { self?.confirmed() } }.resume()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.confirmed() }
        }
        if content.userInfo["rj_event_kind"] as? String == "record_chat" { content.categoryIdentifier = "RJ_CHAT"; number(content) }
        let note = content.userInfo["rj_event_kind"] as? String == "love_note"
        guard let link = content.userInfo["rj_image"] as? String, let url = URL(string: link), url.scheme == "https" else { if note { refreshWidgets() } else if content.categoryIdentifier == "RJ_CHAT" { refreshChat() } else { finish() }; return }
        download = URLSession.shared.downloadTask(with: url) { [weak self] file, response, _ in
            if let file, let http = response as? HTTPURLResponse, http.statusCode == 200 {
                let type = http.mimeType == "image/png" ? "png" : http.mimeType == "image/heic" ? "heic" : "jpg"
                // The Home Screen shows the drawing at once, although RJ Love is closed.
                if note, let id = content.userInfo["rj_note_id"] as? String, let data = try? Data(contentsOf: file) { LoveWidgetLink.storeImage(data, id: id) }
                let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + type)
                if (try? FileManager.default.moveItem(at: file, to: target)) != nil,
                   let attachment = try? UNNotificationAttachment(identifier: "moment", url: target) { content.attachments = [attachment] }
            }
            if note { self?.refreshWidgets() } else { self?.finish() }
        }
        download?.resume()
    }
    /// The server says how many messages wait. An older one does not, then this iPhone counts on from what the app knew last.
    private func number(_ content: UNMutableNotificationContent) {
        let store = UserDefaults(suiteName: "group.de.rj.love")
        let count = content.badge?.intValue ?? (store?.integer(forKey: "rjlove.badge") ?? 0) + 1
        content.badge = NSNumber(value: count); store?.set(count, forKey: "rjlove.badge")
    }
    private func refreshWidgets() {
        Task { _ = await LoveWidgetLink.refresh(); WidgetCenter.shared.reloadAllTimelines(); finish() }
    }
    /// The chat widget follows. The message itself never waits longer than a moment for it.
    private func refreshChat() {
        Task { _ = await LoveWidgetLink.refresh(); WidgetCenter.shared.reloadTimelines(ofKind: LoveWidgetLink.chatKind); finish() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.finish() }
    }
    override func serviceExtensionTimeWillExpire() { download?.cancel(); confirming = false; finish() }
    private func finish() {
        DispatchQueue.main.async { [self] in
            ready = true
            guard !confirming, let handler, let content else { return }
            self.handler = nil; handler(personal(content))
        }
    }
    private func confirmed() { guard confirming else { return }; confirming = false; if ready { finish() } }
    /// Shows the message as coming from a person, with a round picture, like in Messages.
    private func personal(_ content: UNMutableNotificationContent) -> UNNotificationContent {
        guard let sender = content.userInfo["rj_sender"] as? [String: Any], let id = sender["id"] as? String, let name = sender["name"] as? String, !name.isEmpty else { return content }
        // iOS replaces the title with the name. What the title said moves into the text.
        if content.title != name, !content.title.isEmpty { content.body = content.body.isEmpty ? content.title : content.title + "\n" + content.body }
        let person = INPerson(personHandle: INPersonHandle(value: id, type: .unknown), nameComponents: nil, displayName: name, image: face(name), contactIdentifier: nil, customIdentifier: id)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText, content: content.body, speakableGroupName: nil, conversationIdentifier: "rjlove-" + id, serviceName: "RJ Love", sender: person, attachments: nil)
        let interaction = INInteraction(intent: intent, response: nil); interaction.direction = .incoming; interaction.donate(completion: nil)
        return (try? content.updating(from: intent)) ?? content
    }
    private func face(_ name: String) -> INImage? {
        // The profile picture of the other person, stored there by the app.
        if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.de.rj.love"), let picture = try? Data(contentsOf: folder.appendingPathComponent("avatar-partner.jpg")), !picture.isEmpty { return INImage(imageData: picture) }
        let size = CGSize(width: 160, height: 160)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let colors = [UIColor(red: 0.98, green: 0.36, blue: 0.55, alpha: 1).cgColor, UIColor(red: 0.62, green: 0.38, blue: 0.95, alpha: 1).cgColor]
            if let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) { context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 160, y: 160), options: []) }
            let letter = String(name.prefix(1)).uppercased() as NSString, style: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 82, weight: .bold), .foregroundColor: UIColor.white], box = letter.size(withAttributes: style)
            letter.draw(at: CGPoint(x: (160 - box.width) / 2, y: (160 - box.height) / 2), withAttributes: style)
        }
        return image.pngData().map(INImage.init(imageData:))
    }
}
