import CoreLocation
import SwiftUI

/// Everything known about the shown place. It lies over the map, so the map stays where it is.
struct PlaceDetails: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let place: String?
    let address: String
    let coordinate: CLLocationCoordinate2D?
    let accuracy: Double?
    let distance: Measurement<UnitLength>?
    let minutes: Double?
    let route: () -> Void
    @State private var copied = false
    private var presence: PresencePayload? { app.partner?.presence }
    private var name: String { app.partner?.displayName ?? "Schatzi" }

    var body: some View {
        NavigationStack {
            List {
                Section { whereabouts }
                Section { facts }
                Section { actions }
            }
            .listSectionSpacing(14).contentMargins(.top, 6, for: .scrollContent)
            .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Schließen", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("place-close") } }
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .accessibilityIdentifier("place-details")
    }
    private var whereabouts: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let spot = presence?.place { Label(spot.name, systemImage: spot.symbol).font(.headline) }
            if let place, place != address, place != presence?.place?.name { Text(place).font(presence?.place == nil ? .headline : .body) }
            Text(address).foregroundStyle(place == nil ? .primary : .secondary).textSelection(.enabled)
        }
    }
    @ViewBuilder private var facts: some View {
        if let date = presence?.locationTimestamp?.rjDate {
            TimelineView(.periodic(from: .now, by: 10)) { tick in row("Aktualisiert", ChatWhereabouts.age(date, now: tick.date), "clock") }
        }
        if let accuracy { row("Genauigkeit", "auf etwa \(Int(max(1, accuracy.rounded()))) m", "scope") }
        if let building = presence?.building {
            row(building.level != nil ? "Stockwerk" : "Aufenthalt", building.floorWords ?? "Im Gebäude", "building.2")
            if let height = building.heightWords { row("Höhe im Haus", height, "arrow.up.and.down") }
        }
        if let altitude = presence?.altitude, let blur = presence?.verticalAccuracy, blur <= 20 { row("Höhe über dem Meer", "\(Int(altitude.rounded())) m, auf \(Int(max(1, blur.rounded()))) m genau", "mountain.2") }
        if let distance { row("Entfernung", distance.formatted(.measurement(width: .abbreviated, usage: .road)), "arrow.left.and.right") }
        if let minutes { row("Mit dem Auto", "\(Int(minutes.rounded())) Min.", "car") }
        if let speed = presence?.speed, speed > 0.7 { row("Tempo", "\(Int((speed * 3.6).rounded())) km/h", "speedometer") }
        if let source = presence?.watch?.source { row("Standort von", source == "watch" ? "Apple Watch" : "iPhone", source == "watch" ? "applewatch" : "iphone") }
    }
    @ViewBuilder private var actions: some View {
        Button("Route in Karten", systemImage: "arrow.triangle.turn.up.right.diamond") { route() }.disabled(coordinate == nil)
        Button(copied ? "Kopiert" : "Adresse kopieren", systemImage: copied ? "checkmark" : "doc.on.doc") { UIPasteboard.general.string = address; Haptics.success(); withAnimation { copied = true } }
        Button("Profil von \(name)", systemImage: "person.crop.circle") {
            dismiss()
            Task { try? await Task.sleep(for: .milliseconds(350)); app.open(.partner) }
        }.accessibilityIdentifier("place-profile")
    }
    private func row(_ title: String, _ value: String, _ symbol: String) -> some View {
        LabeledContent { Text(value).monospacedDigit() } label: { Label(title, systemImage: symbol) }
    }
}
