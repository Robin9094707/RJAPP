import SwiftUI

struct PlexCinemaInformation: View {
    let details: PlexCinemaDetails?
    var body: some View {
        if let details {
            VStack(alignment: .leading,spacing: 9) {
                let badges = [details.year, details.rating, details.resolution.map { $0.isEmpty ? "" : $0+"p" },details.videoCodec?.uppercased(),details.audioCodec?.uppercased()].compactMap { $0 }.filter { !$0.isEmpty }
                if !badges.isEmpty { Text(badges.joined(separator: " · ")).font(.caption.bold()).foregroundStyle(LovePalette.violet) }
                if let device = details.device { Label(device,systemImage: "tv").font(.caption) }
                if let server = details.serverName { Label(server,systemImage: "externaldrive").font(.caption).foregroundStyle(.secondary) }
                if let summary = details.summary, !summary.isEmpty { Text(summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(5) }
            }
        }
    }
}
