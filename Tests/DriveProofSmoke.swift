import Foundation

/// Invented ways: real drives have to be found, jumping positions never.
@main enum DriveProofSmoke {
    static var failures = 0
    static let zero = Date(timeIntervalSince1970: 1_800_000_000)
    static func fix(_ t: Double, _ east: Double, _ north: Double, _ speed: Double?, _ accuracy: Double = 8) -> DriveProof.Fix {
        .init(at: zero.addingTimeInterval(t), latitude: 51 + north / 111_195, longitude: 7 + east / (111_195 * cos(51 * .pi / 180)), accuracy: accuracy, speed: speed)
    }
    /// The second at which the drive is noticed, or nil.
    static func run(_ fixes: [DriveProof.Fix], _ chip: DriveProof.Chip, still: Bool = false, doubted: Bool = false) -> Double? {
        var proof = DriveProof()
        for f in fixes { proof.add(f); if proof.rolling(chip: chip, still: still, doubted: doubted, at: f.at) { return f.at.timeIntervalSince(zero) } }
        return nil
    }
    static func check(_ name: String, _ found: Double?, _ ok: (Double?) -> Bool) { let good = ok(found); if !good { failures += 1 }; print(good ? "ok  " : "FEHLER", name, found.map { "\(Int($0)) s" } ?? "keine Fahrt") }
    static func drive(_ v: Double, every: Double = 4, _ count: Int = 40) -> [DriveProof.Fix] { (0..<count).map { fix(Double($0) * every, Double($0) * every * v, 0, v) } }
    static func jumps(every: Double, _ far: Double, _ speed: Double?) -> [DriveProof.Fix] { (0..<60).map { fix(Double($0) * every, $0 % 2 == 0 ? 0 : far, 0, speed, 30) } }
    static func quick() -> [DriveProof.Fix] { (0..<60).map { i in let t = Double(i / 2 * 20 + i % 2); return fix(t, i % 2 == 0 ? 0 : 298, 0, 60, 30) } }
    static func main() {
        let never: (Double?) -> Bool = { $0 == nil }, within: (Double) -> (Double?) -> Bool = { limit in { ($0 ?? 1e9) <= limit } }
        check("Stadt, Chip sagt Auto", run(drive(10), .car), within(25))
        check("Stau mit 20 km/h", run(drive(5.6), .car), within(40))
        check("Chip schweigt", run(drive(13), .unknown), within(45))
        check("Chip schweigt, liegt ruhig", run(drive(20), .unknown, still: true), within(60))
        check("nach dem Verwerfen wirklich los", run(drive(14), .car, doubted: true), within(70))
        let curve = (0..<40).map { i -> DriveProof.Fix in let a = Double(i) * 0.12; return fix(Double(i) * 4, 330 * sin(a), 330 * (1 - cos(a)), 10) }
        check("Kurvenfahrt", run(curve, .car), within(30))
        for chip in [DriveProof.Chip.car, .maybe, .still, .unknown] {
            // What happened: between two spots 300 m apart, without a speed of its own.
            check("WLAN springt (\(chip))", run(jumps(every: 8, 300, nil), chip), never)
            check("springt mit erfundenem Tempo (\(chip))", run(jumps(every: 8, 300, 37), chip), never)
            check("springt in einer Sekunde (\(chip))", run(quick(), chip), never)
            check("liegt still, Tempo spinnt (\(chip))", run(jumps(every: 5, 12, 12), chip), never)
        }
        check("zu Fuß", run(drive(1.5), .foot), never)
        check("Joggen", run(drive(3.4), .foot), never)
        check("Fahrrad", run(drive(7), .bike), never)
        check("einmal weit weg", run([fix(0, 0, 0, 0), fix(20, 0, 0, 0), fix(24, 400, 0, 30), fix(40, 0, 0, 0), fix(60, 0, 0, 0)], .car), never)
        for (v, e, a, ok) in [(298.0, 1.0, 30.0, false), (12, -1, 10, false), (12, 1, 10, true), (12, 9, 10, false), (12, 1, 90, false)] { let good = (DriveProof.trusted(speed: v, error: e, accuracy: a) != nil) == ok; if !good { failures += 1 }; print(good ? "ok  " : "FEHLER", "Tempo \(v) ±\(e)") }
        // What the motion chip remembers after RJ Love was closed on the way.
        let base = Date(timeIntervalSince1970: 1_800_000_000), t = { (m: Double) in base.addingTimeInterval(m * 60) }
        func piece(_ m: Double, _ chip: DriveProof.Chip) -> RideStory.Piece { .init(start: t(m), chip: chip) }
        func story(_ name: String, _ pieces: [RideStory.Piece], _ steps: [Int], _ end: Double, _ want: RideStory.Verdict) {
            let got = RideStory.judge(pieces, steps: steps, from: t(0), until: t(end)), good = got == want; if !good { failures += 1 }; print(good ? "ok  " : "FEHLER", name, good ? "" : "\(got)")
        }
        story("geschlossen und weitergefahren", [piece(0, .car), piece(9, .still)], [], 10, .riding(since: t(0)))
        story("ausgestiegen und gegangen", [piece(0, .car), piece(5, .foot), piece(9, .still)], [420], 10, .left(at: t(5)))
        story("kurz zur Bahntür", [piece(0, .car), piece(5, .foot), piece(5.7, .car)], [], 10, .riding(since: t(0)))
        story("Handy wackelt ohne Schritte", [piece(0, .car), piece(5, .foot), piece(8, .car)], [6], 10, .riding(since: t(0)))
        story("lange nichts", [piece(0, .still)], [], 40, .unknown)
        for (steps, lately, seconds, ok) in [(220, 100, 120.0, true), (40, 40, 30, false), (200, 0, 120, false), (60, 30, 200, false)] { let good = RideStory.walking(steps: steps, lately: lately, seconds: seconds) == ok; if !good { failures += 1 }; print(good ? "ok  " : "FEHLER", "\(steps) Schritte in \(Int(seconds)) s") }
        if failures > 0 { print(failures, "Fehler"); exit(1) }
        print("DriveProofSmoke bestanden")
    }
}
