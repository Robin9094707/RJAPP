import Foundation

@main struct LinkVideoSmoke {
    static func player(_ text: String) -> String {
        guard let video = LinkVideo.find(URL(string: text)!) else { return "-" }
        switch video.player { case .frame(let url), .file(let url): return url.absoluteString; case .unresolved: return "?" }
    }
    static func check(_ text: String, _ part: String) { let found = player(text); precondition(part == "-" || part == "?" ? found == part : found.contains(part), "\(text) -> \(found)") }
    static func main() {
        check("https://youtu.be/jNQXAC9IVRw?t=1m5s", "embed/jNQXAC9IVRw?playsinline=1&autoplay=1&rel=0&start=65")
        check("https://m.youtube.com/watch?v=jNQXAC9IVRw&list=x", "embed/jNQXAC9IVRw"); check("https://www.youtube.com/@somebody", "-")
        precondition(LinkVideo.find(URL(string: "https://youtube.com/shorts/jNQXAC9IVRw")!)?.shape == .tall)
        check("https://www.tiktok.com/@a/video/6718335390845095173?x=1", "player/v1/6718335390845095173"); check("https://vm.tiktok.com/ZMabc/", "?"); check("https://www.tiktok.com/@a", "-")
        check("https://www.instagram.com/reel/Cabc_-1/?igsh=1", "instagram.com/reel/Cabc_-1/embed/"); check("https://www.instagram.com/someone/reel/Cabc/", "reel/Cabc/embed"); check("https://www.instagram.com/someone/", "-")
        check("https://www.facebook.com/reel/123", "href=https%3A%2F%2Fwww%2Efacebook%2Ecom%2Freel%2F123"); check("https://fb.watch/abc/", "?"); check("https://www.facebook.com/share/r/abc/", "?"); check("https://www.facebook.com/events/1", "-")
        check("https://vimeo.com/76979871/abcdef1234", "video/76979871?autoplay=1&playsinline=1&h=abcdef1234"); check("https://x.com/a/status/20", "id=20"); check("https://clips.twitch.tv/Abc-1", "clip=Abc-1")
        check("https://open.spotify.com/intl-de/track/4PTG3Z6ehGkBFwjybzWkR8", "embed/track/4PTG3Z6ehGkBFwjybzWkR8"); check("https://music.apple.com/de/album/x/123?i=4", "embed.music.apple.com/de/album/x/123?i=4")
        check("https://example.com/film.mp4", "film.mp4"); check("https://example.com/", "-"); check("https://notyoutube.com/watch?v=jNQXAC9IVRw", "-")
        // Nothing but plain signs may reach a player address.
        check("https://youtu.be/%22%3E%3Cscript", "-"); check("https://www.instagram.com/reel/%22onload/", "-")
        print("LinkVideo OK")
    }
}
