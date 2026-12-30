import AppIntents
import SwiftUI
import WidgetKit
struct EmergencyFartControl: ControlWidget {
    static let kind="de.rj.love.emergency-fart"
    var body:some ControlWidgetConfiguration {
        StaticControlConfiguration(kind:Self.kind) {
            ControlWidgetButton(action:EmergencyFartIntent()) {Label("Notfallfurz",systemImage:"cloud.fill")}
        }.displayName("Notfallfurz").description("Öffnet den Recorder und startet nach Mikrofonfreigabe eine Aufnahme. Sie ersetzt einen alten Entwurf.")
    }
}
