import Foundation

/// Walks up and down invented stairs: with noise, weather, lifts, hills and a sleeping app.
@main enum FloorSmoke {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ gauge: FloorGauge) { if !ok { failures += 1 }; print(ok ? "ok  " : "FEHLER", name, String(format: "%.1f m", gauge.height), gauge.reading.map { "\($0.level.map(String.init) ?? "–") sicher:\($0.sure)" } ?? "unbekannt") }
    struct Walk {
        var gauge = FloorGauge(), clock = 0.0, truth = 0.0, weather = 0.0, seed: UInt64 = 7, drift = 0.0
        mutating func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return (Double(seed >> 33) / Double(1 << 31) - 0.5) * 0.24 }
        /// `rate` metres a second upwards for so many seconds.
        mutating func go(_ seconds: Int, _ rate: Double = 0) { for _ in 0..<seconds { clock += 1.05; truth += rate * 1.05; weather += drift * 1.05; gauge.sample(clock, truth + weather + noise()) } }
        mutating func out() { gauge.outdoors(51.2, 6.7, at: clock) }
        mutating func enter() { out(); go(15); gauge.covered(); gauge.covered() }
    }
    static func main() {
        func run(_ name: String, drift: Double = 0, _ way: (inout Walk) -> Void, _ expect: (FloorGauge.Reading?) -> Bool) { var w = Walk(); w.drift = drift; w.go(12); way(&w); check(name, expect(w.gauge.reading), w.gauge) }
        func floor(_ n: Int) -> (FloorGauge.Reading?) -> Bool { { $0?.level == n && $0?.sure == true } }
        run("Erdgeschoss", { $0.enter(); $0.go(60) }, floor(0))
        run("zwei Treppen", { $0.enter(); $0.go(24, 0.25); $0.go(30) }, floor(2))
        run("drei mit Pausen auf dem Absatz", { $0.enter(); for _ in 0..<6 { $0.go(6, 0.25); $0.go(3) }; $0.go(30) }, floor(3))
        run("langsam in den ersten Stock", { $0.enter(); $0.go(20, 0.15); $0.go(30) }, floor(1))
        run("Aufzug in den fünften", { $0.enter(); $0.go(10, 1.48); $0.go(30) }, floor(5))
        run("Keller", { $0.enter(); $0.go(12, -0.25); $0.go(20) }, floor(-1))
        run("hoch und wieder herunter", { $0.enter(); $0.go(24, 0.25); $0.go(300); $0.go(24, -0.25); $0.go(20) }, floor(0))
        run("drei Stunden Wetter im zweiten Stock", drift: 1.5 / 3600, { $0.enter(); $0.go(24, 0.25); $0.go(10_800) }, floor(2))
        run("Sturm im zweiten Stock", drift: -12.0 / 3600, { $0.enter(); $0.go(24, 0.25); $0.go(7200) }, floor(2))
        run("hohe Räume: nur Meter", { $0.enter(); $0.go(18, 0.25); $0.go(20) }, { $0 != nil && $0?.level == nil && $0?.sure == false })
        run("Berg im Freien", { w in for _ in 0..<40 { w.go(10, 0.1); w.out() } }, { $0 == nil })
        run("nie draußen gesehen", { $0.go(60); $0.go(24, 0.25); $0.go(20) }, { $0 == nil })
        run("Auto danach", { $0.enter(); $0.go(24, 0.25); $0.gauge.lost(); $0.go(30) }, { $0 == nil })
        run("gutes GPS am Fenster", { w in w.enter(); w.go(24, 0.25); for _ in 0..<4 { w.go(10); w.out() } }, floor(2))
        run("wieder draußen", { w in w.enter(); w.go(24, 0.25); w.go(5); w.out(); w.go(24, -0.25); w.gauge.outdoors(51.2005, 6.7, at: w.clock); w.go(20) }, { $0 == nil })
        run("App schlief kurz im Aufzug", { $0.enter(); $0.clock += 50; $0.truth += 9.3; $0.go(40) }, floor(3))
        run("Barometer neu gestartet, Treppen gezählt", { $0.enter(); $0.gauge.restart(); $0.gauge.stairs(2); $0.truth = 0; $0.go(40) }, { $0?.level == 2 && $0?.sure == false })
        run("Autotür und Windstoß", { $0.enter(); $0.truth += 0.4; $0.go(2); $0.truth -= 0.4; $0.go(30) }, floor(0))
        var slept = FloorGauge(); slept.sample(1, 0); let long = slept.sample(5000, 4); check("lange Pause braucht Treppen", !long && abs(slept.height) < 0.1, slept)
        var saved = Walk(); saved.go(12); saved.enter(); saved.go(24, 0.25); saved.go(20)
        let back = try! JSONDecoder().decode(FloorGauge.self, from: JSONEncoder().encode(saved.gauge)); check("gesichert und geladen", back.reading == saved.gauge.reading, back)
        print(failures == 0 ? "Stockwerke: alles in Ordnung" : "\(failures) Fehler"); exit(failures == 0 ? 0 : 1)
    }
}
