import Foundation

/// What the sound of an iPhone currently comes out of.
struct AudioPresence: Codable, Hashable, Sendable {
    var kind: String
    var name: String?
    var playing: Bool?
    var volume: Double?
    /// Radio cap for Bluetooth on that iPhone.
    var limit: Double?
    var limitOn: Bool?
    var since: String?
    enum CodingKeys: String, CodingKey { case kind, name, playing, volume, limit, since; case limitOn = "limit_on" }
    var bluetooth: Bool { ["airpods", "airpods_pro", "airpods_max", "beats", "bluetooth", "hearing"].contains(kind) }
    var worn: Bool { bluetooth || kind == "wired" }
    var genuine: Bool { ["airpods", "airpods_pro", "airpods_max"].contains(kind) }
    var title: String {
        switch kind { case "airpods": "AirPods"; case "airpods_pro": "AirPods Pro"; case "airpods_max": "AirPods Max"; case "beats": "Beats"; case "hearing": "Hörgeräte"; case "car": "Auto"; case "airplay": "AirPlay"; case "wired": "Kabel-Kopfhörer"; case "bluetooth": "Bluetooth-Gerät"; default: "iPhone-Lautsprecher" }
    }
    var symbol: String {
        switch kind { case "airpods": "airpods"; case "airpods_pro": "airpods.pro"; case "airpods_max": "airpods.max"; case "beats": "beats.headphones"; case "hearing": "hearingdevice.ear"; case "car": "car.fill"; case "airplay": "airplay.audio"; case "wired": "headphones"; case "bluetooth": "headphones"; default: "iphone.gen3" }
    }
}
struct MusicPresence: Codable, Hashable, Sendable { var title: String; var artist: String?; var album: String?; var source: String? }
