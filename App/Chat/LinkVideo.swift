import Foundation

/// What stands behind a link, if it can be played right here. Only the official players of each service are used.
struct LinkVideo: Equatable, Sendable {
    enum Shape: Sendable { case wide, tall, sound, page }
    enum Player: Equatable, Sendable { case frame(URL), file(URL), unresolved }
    var service: String
    var symbol = "play.rectangle.fill"
    var shape = Shape.wide
    var player: Player
    /// Where a small picture and the title come from without loading the whole page.
    var about: URL?

    static func find(_ url: URL) -> LinkVideo? {
        guard ["http", "https"].contains(url.scheme?.lowercased()), var host = url.host()?.lowercased() else { return nil }
        for start in ["www.", "m.", "mobile.", "web."] where host.hasPrefix(start) { host = String(host.dropFirst(start.count)) }
        let parts = url.pathComponents.filter { $0 != "/" }, first = parts.first ?? ""
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        /// Only plain signs ever reach a player address.
        func plain(_ text: String?) -> String? { text.flatMap { !$0.isEmpty && $0.count < 120 && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") } ? $0 : nil } }
        func after(_ name: String) -> String? { parts.firstIndex(of: name).flatMap { $0 + 1 < parts.count ? plain(parts[$0 + 1]) : nil } }
        func made(_ text: String) -> URL { URL(string: text)! }
        let whole = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        func oembed(_ address: String) -> URL? { URL(string: address + whole) }

        switch host {
        case "youtube.com", "youtu.be", "music.youtube.com", "youtube-nocookie.com":
            let short = after("shorts")
            guard let id = host == "youtu.be" ? plain(first) : short ?? plain(query["v"]) ?? after("live") ?? after("embed"), id.count == 11 else { return nil }
            let start = (query["t"] ?? query["start"]).flatMap(seconds) ?? 0
            return LinkVideo(service: "YouTube", shape: short != nil ? .tall : .wide, player: .frame(made("https://www.youtube.com/embed/\(id)?playsinline=1&autoplay=1&rel=0&start=\(start)")), about: oembed("https://www.youtube.com/oembed?format=json&url="))
        case "tiktok.com", "vm.tiktok.com", "vt.tiktok.com":
            if let id = after("video"), id.allSatisfy(\.isNumber) { return LinkVideo(service: "TikTok", symbol: "music.note", shape: .tall, player: .frame(made("https://www.tiktok.com/player/v1/\(id)?autoplay=1&loop=1&rel=0&music_info=1&description=1")), about: oembed("https://www.tiktok.com/oembed?url=")) }
            if host != "tiktok.com" || first == "t" { return LinkVideo(service: "TikTok", symbol: "music.note", shape: .tall, player: .unresolved, about: oembed("https://www.tiktok.com/oembed?url=")) }
            return nil
        case "instagram.com", "instagr.am":
            if first == "share" { return LinkVideo(service: "Instagram", symbol: "camera.fill", shape: .tall, player: .unresolved) }
            for kind in ["reel", "reels", "p", "tv"] { if let code = after(kind) { return LinkVideo(service: "Instagram", symbol: "camera.fill", shape: .tall, player: .frame(made("https://www.instagram.com/\(kind == "reels" ? "reel" : kind)/\(code)/embed/"))) } }
            return nil
        case "facebook.com", "fb.watch", "fb.com":
            if host == "fb.watch" || first == "share" && parts.count > 1 && ["r", "v"].contains(parts[1]) { return LinkVideo(service: "Facebook", shape: .tall, player: .unresolved) }
            let reel = after("reel")
            guard reel != nil || parts.contains("videos") || first == "watch" && plain(query["v"]) != nil || first == "video.php" else { return nil }
            return LinkVideo(service: "Facebook", shape: reel != nil ? .tall : .wide, player: .frame(made("https://www.facebook.com/plugins/video.php?show_text=false&autoplay=true&href=\(whole)")))
        case "vimeo.com", "player.vimeo.com":
            guard let id = parts.last(where: { $0.count > 5 && $0.allSatisfy(\.isNumber) }) else { return nil }
            let key = plain(query["h"]) ?? parts.last.flatMap { $0 != id ? plain($0) : nil }
            return LinkVideo(service: "Vimeo", player: .frame(made("https://player.vimeo.com/video/\(id)?autoplay=1&playsinline=1" + (key.map { "&h=" + $0 } ?? ""))), about: oembed("https://vimeo.com/api/oembed.json?url="))
        case "dailymotion.com", "dai.ly":
            guard let id = host == "dai.ly" ? plain(first) : after("video") else { return nil }
            return LinkVideo(service: "Dailymotion", player: .frame(made("https://geo.dailymotion.com/player.html?video=\(id)")), about: oembed("https://www.dailymotion.com/services/oembed?format=json&url="))
        case "twitch.tv", "clips.twitch.tv", "go.twitch.tv":
            let home = "parent=" + LinkVideo.home
            if let clip = host == "clips.twitch.tv" ? plain(first) : after("clip") { return LinkVideo(service: "Twitch", player: .frame(made("https://clips.twitch.tv/embed?autoplay=true&clip=\(clip)&\(home)"))) }
            if let id = after("videos") { return LinkVideo(service: "Twitch", player: .frame(made("https://player.twitch.tv/?video=\(id)&\(home)"))) }
            guard parts.count == 1, let channel = plain(first), !["directory", "downloads", "settings"].contains(channel) else { return nil }
            return LinkVideo(service: "Twitch", player: .frame(made("https://player.twitch.tv/?channel=\(channel)&\(home)")))
        case "x.com", "twitter.com":
            guard let id = after("status"), id.allSatisfy(\.isNumber) else { return nil }
            return LinkVideo(service: "X", symbol: "text.bubble.fill", shape: .page, player: .frame(made("https://platform.twitter.com/embed/Tweet.html?dnt=true&lang=de&id=\(id)")))
        case "threads.net", "threads.com":
            guard let code = after("post"), let name = parts.first(where: { $0.hasPrefix("@") }), plain(String(name.dropFirst()).replacingOccurrences(of: ".", with: "")) != nil else { return nil }
            return LinkVideo(service: "Threads", symbol: "text.bubble.fill", shape: .page, player: .frame(made("https://www.threads.net/\(name)/post/\(code)/embed")))
        case "reddit.com", "old.reddit.com", "redd.it":
            if host == "redd.it" || parts.count > 2 && parts[2] == "s" { return LinkVideo(service: "Reddit", symbol: "text.bubble.fill", shape: .page, player: .unresolved) }
            guard let id = after("comments"), let sub = after("r") else { return nil }
            return LinkVideo(service: "Reddit", symbol: "text.bubble.fill", shape: .page, player: .frame(made("https://embed.reddit.com/r/\(sub)/comments/\(id)/?embed=true")), about: oembed("https://www.reddit.com/oembed?url="))
        case "streamable.com":
            guard let id = plain(parts.last) else { return nil }
            return LinkVideo(service: "Streamable", player: .frame(made("https://streamable.com/e/\(id)?autoplay=1")), about: oembed("https://api.streamable.com/oembed.json?url="))
        case "loom.com":
            guard let id = after("share") else { return nil }
            return LinkVideo(service: "Loom", player: .frame(made("https://www.loom.com/embed/\(id)?autoplay=1")), about: oembed("https://www.loom.com/v1/oembed?url="))
        case "pinterest.com", "pinterest.de", "de.pinterest.com", "pin.it":
            if host == "pin.it" { return LinkVideo(service: "Pinterest", symbol: "pin.fill", shape: .page, player: .unresolved) }
            guard let id = after("pin"), id.allSatisfy(\.isNumber) else { return nil }
            return LinkVideo(service: "Pinterest", symbol: "pin.fill", shape: .page, player: .frame(made("https://assets.pinterest.com/ext/embed.html?id=\(id)")), about: oembed("https://www.pinterest.com/oembed.json?url="))
        case "open.spotify.com", "spotify.link":
            if host == "spotify.link" { return LinkVideo(service: "Spotify", symbol: "music.note", shape: .sound, player: .unresolved) }
            for kind in ["track", "album", "playlist", "episode", "show", "artist"] { if let id = after(kind) { return LinkVideo(service: "Spotify", symbol: kind == "episode" || kind == "show" ? "mic.fill" : "music.note", shape: .sound, player: .frame(made("https://open.spotify.com/embed/\(kind)/\(id)")), about: oembed("https://open.spotify.com/oembed?url=")) } }
            return nil
        case "soundcloud.com", "on.soundcloud.com":
            if host == "on.soundcloud.com" { return LinkVideo(service: "SoundCloud", symbol: "waveform", shape: .sound, player: .unresolved) }
            guard parts.count > 1 else { return nil }
            return LinkVideo(service: "SoundCloud", symbol: "waveform", shape: .sound, player: .frame(made("https://w.soundcloud.com/player/?auto_play=true&visual=true&url=\(whole)")), about: oembed("https://soundcloud.com/oembed?format=json&url="))
        case "music.apple.com", "podcasts.apple.com":
            guard parts.count > 2, var inside = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            inside.scheme = "https"; inside.host = "embed." + host
            return inside.url.map { LinkVideo(service: host.hasPrefix("music") ? "Apple Music" : "Podcasts", symbol: host.hasPrefix("music") ? "music.note" : "mic.fill", shape: .sound, player: .frame($0)) }
        default:
            switch url.pathExtension.lowercased() {
            case "mp4", "mov", "m4v", "m3u8": return LinkVideo(service: host, player: .file(url))
            case "mp3", "m4a", "aac", "wav": return LinkVideo(service: host, symbol: "waveform", shape: .sound, player: .file(url))
            default: return nil
            }
        }
    }
    /// "1h2m3s", "95s" or just "95".
    static func seconds(_ text: String) -> Int? {
        if let number = Int(text) { return max(0, number) }
        var sum = 0, digits = ""
        for sign in text.lowercased() { if sign.isASCII, sign.isNumber { digits.append(sign); continue }; guard let value = Int(digits), value < 100_000, let times = ["h": 3600, "m": 60, "s": 1][sign] else { return nil }; sum += value * times; digits = "" }
        return digits.isEmpty && sum > 0 ? sum : nil
    }
    static let home = (Bundle.main.bundleIdentifier ?? "de.rj.love").lowercased()
    /// Short links only say where they lead when they are followed. Consent and sign-in pages carry the real address with them.
    static func resolve(_ url: URL) async -> (URL, LinkVideo)? {
        var call = URLRequest(url: url, timeoutInterval: 12)
        call.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        guard let (_, answer) = try? await URLSession.shared.data(for: call), var end = answer.url else { return nil }
        if let items = URLComponents(url: end, resolvingAgainstBaseURL: false)?.queryItems, let next = items.first(where: { ["next", "continue", "u"].contains($0.name) })?.value.flatMap(URL.init(string:)), next.host() != nil { end = next }
        guard let video = find(end), video.player != .unresolved else { return nil }
        return (end, video)
    }
}
