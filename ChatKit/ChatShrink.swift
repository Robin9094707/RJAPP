import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pictures and videos travel smaller than they were taken, unless somebody wants the original (13.8). What lies in Photos never changes.
enum ChatShrink {
    static let key = "rjlove.send-compact"
    static let pixels = 3000
    /// Shared with the share extension, so both send the same way.
    static var store: UserDefaults { UserDefaults(suiteName: ChatAccess.group) ?? .standard }
    static var on: Bool { store.object(forKey: key) as? Bool ?? true }

    struct Result: Sendable { var file: URL; var mime: String; var width: Double?; var height: Double? }

    /// Nothing comes back when the file stays as it is: too small to matter, transparent, or not smaller afterwards.
    static func picture(_ source: URL, into folder: URL, name: String) -> Result? {
        guard let read = CGImageSourceCreateWithURL(source as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(read) > 0,
              let facts = CGImageSourceCopyPropertiesAtIndex(read, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double else { return nil }
        let before = size(source), longest = max(width, height)
        guard before > 400_000, facts[kCGImagePropertyHasAlpha] as? Bool != true else { return nil }
        let target = folder.appendingPathComponent(name + ".heic"); try? FileManager.default.removeItem(at: target)
        guard let write = CGImageDestinationCreateWithURL(target as CFURL, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        // Directly from file to file: date, place and what belongs to a Live Photo stay, and little memory is needed.
        var how: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.72, kCGImageDestinationPreserveGainMap: true]
        if longest > Double(pixels) { how[kCGImageDestinationImageMaxPixelSize] = pixels }
        CGImageDestinationAddImageFromSource(write, read, CGImageSourceGetPrimaryImageIndex(read), how as CFDictionary)
        guard CGImageDestinationFinalize(write), worth(before, size(target)) else { try? FileManager.default.removeItem(at: target); return nil }
        let factor = min(1, Double(pixels) / longest), turned = (facts[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let wide = (width * factor).rounded(), high = (height * factor).rounded()
        return Result(file: target, mime: "image/heic", width: turned ? high : wide, height: turned ? wide : high)
    }
    static func video(_ source: URL, into folder: URL, name: String) async throws -> Result? {
        let asset = AVURLAsset(url: source), before = size(source)
        guard before > 3_000_000, let seconds = try? await asset.load(.duration).seconds, seconds > 0 else { return nil }
        // Already as light as it would become.
        if let track = try? await asset.loadTracks(withMediaType: .video).first, let room = try? await track.load(.naturalSize), max(room.width, room.height) <= 1920, Double(before) * 8 / seconds < 4_500_000 { return nil }
        let target = folder.appendingPathComponent(name + ".mp4")
        for preset in [AVAssetExportPresetHEVC1920x1080, AVAssetExportPreset1920x1080] {
            try? FileManager.default.removeItem(at: target)
            guard let export = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            export.shouldOptimizeForNetworkUse = true
            do { try await export.export(to: target, as: .mp4) } catch {
                try? FileManager.default.removeItem(at: target)
                // iOS stops this when the app is left. Then it starts again later instead of sending the large file.
                if Task.isCancelled || error is CancellationError || (error as? AVError)?.code == .operationInterrupted { throw error }
                continue
            }
            if worth(before, size(target)) { return Result(file: target, mime: "video/mp4") }
            try? FileManager.default.removeItem(at: target); return nil
        }
        return nil
    }
    private static func worth(_ before: Int64, _ after: Int64) -> Bool { after > 0 && Double(after) < Double(before) * 0.92 }
    private static func size(_ file: URL) -> Int64 { Int64((try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0) }

    /// One message in the outbox. It stands in the chat already, and an interruption loses nothing.
    static func run(_ original: OutboxItem, claiming: Bool) async throws -> OutboxItem {
        var item = original; let home = ChatOutbox.home(item.id)
        let holding = claiming ? Task { while !Task.isCancelled { ChatOutbox.claim(original.id); try? await Task.sleep(for: .seconds(8)) } } : nil
        defer { holding?.cancel() }
        for index in item.files.indices where item.files[index].assetID == nil && item.files[index].sha == nil {
            let entry = item.files[index], source = home.appendingPathComponent(entry.file), name = "\(entry.index)\(entry.isVideo ? "v" : "")-klein"
            guard let kind = item.payload.attachments?[entry.index].kind else { continue }
            let found: Result?
            if kind == .image || kind == .live && !entry.isVideo { found = await Task.detached(priority: .userInitiated) { picture(source, into: home, name: name) }.value }
            else if kind == .video { do { found = try await video(source, into: home, name: name) } catch { throw ChatSendError.offline("Das Video wird gleich weiter vorbereitet.") } }
            else { continue }
            guard let found else { continue }
            // The first file stays beside it until the message is through: the chat may be showing it.
            item.files[index].file = found.file.lastPathComponent; item.files[index].mime = found.mime
            item.files[index].name = (entry.name as NSString).deletingPathExtension + "." + found.file.pathExtension
            item.payload.attachments?[entry.index].mime = found.mime; item.payload.attachments?[entry.index].name = item.files[index].name
            item.payload.attachments?[entry.index].size = Double(size(found.file))
            if let width = found.width, let height = found.height { item.payload.attachments?[entry.index].width = width; item.payload.attachments?[entry.index].height = height }
        }
        item.shrink = nil; try ChatOutbox.write(item)
        return item
    }
}
