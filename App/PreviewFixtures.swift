#if DEBUG
import Foundation
import UIKit
@MainActor enum PreviewFixtures {
    static func moments()->[SharedRecord] {
        return (0..<12).map{index in
            let colors:[UIColor]=[.systemPink,.systemTeal,.systemPurple,.systemOrange]
            let image=UIGraphicsImageRenderer(size:CGSize(width:300,height:300)).image{context in
                colors[index%4].withAlphaComponent(0.3).setFill();context.fill(CGRect(x:0,y:0,width:300,height:300))
                let icon=UIImage(systemName:["leaf.fill","heart.fill","sun.max.fill","moon.stars.fill"][index%4])?.withTintColor(colors[index%4],renderingMode:.alwaysOriginal);icon?.draw(in:CGRect(x:90,y:70,width:120,height:120))
                (["Unser Spaziergang","Kleine Lieblingsmomente","Zusammen unterwegs","Ein Abend für uns"][index%4] as NSString).draw(in:CGRect(x:20,y:240,width:260,height:50),withAttributes:[.font:UIFont.systemFont(ofSize:17,weight:.semibold),.foregroundColor:UIColor.darkGray])
            }
            let bytes=image.jpegData(compressionQuality:0.8)!,date=Calendar.current.date(byAdding:.day,value:-index*9,to:.now)!
            var p=RecordPayload(caption:["Unser Spaziergang","Kleine Lieblingsmomente","Zusammen unterwegs","Ein Abend für uns"][index%4]);p.imageBase64=bytes.base64EncodedString();p.posterBase64=p.imageBase64;p.mediaKind="image";p.capturedAt=date.rjISO8601;p.latitude=51.43+Double(index%5)*0.007;p.longitude=6.76+Double(index%4)*0.01
            return SharedRecord(id:UUID().uuidString,kind:.moment,ownerID:index%2==0 ? "me":"partner",payload:p,createdAt:date.rjISO8601,updatedAt:date.rjISO8601)
        }
    }
    static func media()->SelectedMedia {
        let image=UIGraphicsImageRenderer(size:CGSize(width:120,height:120)).image{context in UIColor.systemPink.setFill();context.fill(CGRect(x:0,y:0,width:120,height:120))}
        let bytes=image.jpegData(compressionQuality:0.8)!
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".jpg")
        try! bytes.write(to:file)
        return SelectedMedia(files:[file],mimeTypes:["image/jpeg"],kind:"image",capturedAt:.now,poster:bytes)
    }
    /// Everything an iPhone can tell, so the profile can be judged without a second device.
    static func enrich(_ p: inout PresencePayload) {
        p.batteryLevel=17;p.lowPowerMode=true;p.focused=true;p.networkType="cellular";p.networkDetail="5G";p.linkQuality="moderate";p.motion="Auto";p.speed=14
        p.ride=ride(ProcessInfo.processInfo.arguments.first{$0.hasPrefix("--preview-ride=")}.map{String($0.dropFirst(15))});p.locationSharing=true;p.latitude=51.2277;p.longitude=6.7735;p.horizontalAccuracy=12;p.locationTimestamp=Date.now.addingTimeInterval(-20).rjISO8601
        p.radioPauseUntil=Date.now.addingTimeInterval(5400).rjISO8601;p.radioPauseMessage="Bin kurz im Kino 🍿";p.appVersion="13.7.0";p.iosVersion="27.3";p.thermal="fair";p.deviceName="iPhone"
        var permissions=PhonePermissions();permissions.outputVolume=0.35;permissions.focusAllowed=true;p.permissions=permissions
        p.audio=AudioPresence(kind:"airpods_pro",name:"AirPods Pro",playing:true,volume:0.55,limit:0.4,limitOn:true);p.music=MusicPresence(title:"Unser Lied",artist:"Die Lieblingsband",source:"Apple Music")
    }
    /// --preview-ride=car, halt, bus, train or run
    static func ride(_ kind: String?) -> PresencePayload.Ride? {
        guard let kind, kind != "run" else { return nil }
        var ride = PresencePayload.Ride(); ride.tripID = "t2"; ride.since = Date.now.addingTimeInterval(-1320).rjISO8601; ride.vehicle = kind == "halt" ? "car" : kind; ride.standing = kind == "halt"; ride.distance = 14_600; ride.speed = kind == "halt" ? 0 : 15; ride.activity = true
        if kind == "bus" { ride.line = "146"; ride.destination = "Zoo"; ride.nextStop = "Stadtpark"; ride.platform = "3" }
        if kind == "train" { ride.line = "RE1"; ride.destination = "Aachen, Hbf"; ride.nextStop = "Mülheim (Ruhr) Hauptbahnhof"; ride.platform = "2"; ride.delay = 4 }
        return ride
    }
    static func surroundings() {
        func screen(_ hours: [Double]) -> SurroundingsReport.Screen { .init(days: zip(SurroundingsReport.Screen.week(), hours).map { .init(day: $0.0.key, seconds: Int($0.1 * 3600)) }, updatedAt: Date.now.addingTimeInterval(-240).rjISO8601) }
        func at(_ minutes: Double) -> String { Date.now.addingTimeInterval(-minutes * 60).rjISO8601 }
        let theirs = SurroundingsReport(
            bluetooth: .init(devices: [.init(name: "AirPods Pro", kind: "headphones", connected: true), .init(name: "Apple Watch", kind: "watch", strength: -48), .init(name: "Soundbar", kind: "speaker", strength: -63), .init(name: "Fernseher", kind: "tv", strength: -76), .init(name: "Zahnbürste", kind: "health", strength: -84), .init(name: "LED-Streifen", kind: "light", strength: -91)], unnamed: 9, updatedAt: at(34)),
            network: .init(wifi: "Sternennetz", type: "wifi", devices: [.init(name: "Drucker im Flur", kind: "printer", detail: "Drucken, Weboberfläche"), .init(name: "Hue Bridge", kind: "light", detail: "HomeKit, Hue"), .init(name: "Küche", kind: "speaker", detail: "AirPlay, AirPlay-Ton"), .init(name: "Wohnzimmer", kind: "tv", detail: "AirPlay, Apple-Gerät")], updatedAt: at(4)), screen: screen([4.2, 5.1, 3.6, 4.9, 6.2, 5.7, 3.35]))
        let mine = SurroundingsReport(bluetooth: .init(devices: [.init(name: "Tastatur", kind: "keyboard", connected: true)], unnamed: 3, updatedAt: at(1)), network: .init(wifi: "Mondlicht", type: "wifi", devices: [.init(name: "Büro", kind: "computer", detail: "Dateifreigabe")], updatedAt: at(1)), screen: screen([3.1, 4.4, 5.0, 2.8, 4.1, 6.5, 2.6]))
        SurroundingsService.shared.pretend(.init(mine: mine, partner: theirs), sharing: Set(SurroundingsPart.allCases))
    }
    /// Invented ways through a big city, measured by nobody.
    static func journey(owner: String, day: Date = Calendar.current.startOfDay(for: .now)) -> Journey {
        // Earlier days end in the evening, today ends now.
        let base = Calendar.current.isDateInToday(day) ? Date.now : day.addingTimeInterval(22*3600)
        func at(_ hours: Double) -> String { base.addingTimeInterval(-hours*3600).rjISO8601 }
        func way(_ a: (Double,Double), _ b: (Double,Double), _ from: Double, _ to: Double, _ speed: Double) -> [TrackPoint] {
            (0...24).map { step in let t=Double(step)/24; return TrackPoint(latitude:a.0+(b.0-a.0)*t+sin(t * .pi*2)*0.0024,longitude:a.1+(b.1-a.1)*t+sin(t * .pi)*0.004,accuracy:8,speed:speed>5&&(9...12).contains(step) ? 0.4:speed>5&&(7...15).contains(step) ? 3.5:speed*(0.35+sin(t * .pi)*0.8),at:at(from+(to-from)*t)) }
        }
        let home=(51.2277,6.7735),park=(51.2205,6.7990),lake=(51.2560,6.7420)
        let ride=ride(ProcessInfo.processInfo.arguments.first{$0.hasPrefix("--preview-ride=")}.map{String($0.dropFirst(15))})
        var journey = Journey(userID:owner,visits:[
            PlaceVisit(id:"v1",latitude:home.0,longitude:home.1,accuracy:18,name:"Zuhause",arrivedAt:at(20),departedAt:at(7),open:false),
            PlaceVisit(id:"v2",latitude:park.0,longitude:park.1,accuracy:45,name:"Stadtpark",arrivedAt:at(6.4),departedAt:at(4.5),open:false),
            PlaceVisit(id:"v3",latitude:lake.0,longitude:lake.1,accuracy:70,name:"Café am See",arrivedAt:at(4),departedAt:at(0),open:true)],
          trips:[
            Trip(id:"t1",mode:"walk",startedAt:at(7),endedAt:at(6.4),distance:2300,maxSpeed:1.9,startLatitude:home.0,startLongitude:home.1,endLatitude:park.0,endLongitude:park.1,startName:"Zuhause",endName:"Stadtpark",open:false,track:way(home,park,7,6.4,1.4)),
            Trip(id:"t2",mode:"car",startedAt:at(4.5),endedAt:at(4),distance:7400,maxSpeed:22,startLatitude:park.0,startLongitude:park.1,endLatitude:lake.0,endLongitude:lake.1,startName:"Stadtpark",endName:"Café am See",open:false,track:way(park,lake,4.5,4,19),stood:190,flow:"some")])
        if let ride, ride.publicTransport { journey.trips[1].vehicle=ride.vehicle;journey.trips[1].line_=ride.line;journey.trips[1].destination=ride.destination;journey.trips[1].stop="Stadtpark";journey.trips[1].platform=ride.platform;journey.trips[1].lastStop="Am See";journey.trips[1].source="vrr" }
        return journey
    }
    private static func older(_ n:Int) -> LoveNote {
        let mine=n%3==0,signal=n%4==0,age=90000+Double(n*n)*9000
        return LoveNote(id:"m\(n)",senderID:mine ? "me":"partner",targetID:mine ? "partner":"me",kind:signal ? "signal":"drawing",signal:signal ? "💋":nil,caption:nil,createdAt:Date.now.addingTimeInterval(-age).rjISO8601,seenAt:Date.now.rjISO8601,hasImage: !signal,senderName:mine ? "Stern":"Sonne")
    }
    static func notes() -> [LoveNote] {
        [LoveNote(id:"n1",senderID:"partner",targetID:"me",kind:"drawing",signal:nil,caption:"Für dich",createdAt:Date.now.addingTimeInterval(-300).rjISO8601,seenAt:nil,hasImage:true,senderName:"Sonne"),
         LoveNote(id:"n2",senderID:"me",targetID:"partner",kind:"signal",signal:"😘",caption:nil,createdAt:Date.now.addingTimeInterval(-4000).rjISO8601,seenAt:Date.now.rjISO8601,hasImage:false,senderName:"Stern"),
         LoveNote(id:"n3",senderID:"me",targetID:"partner",kind:"drawing",signal:nil,caption:"Bis später",createdAt:Date.now.addingTimeInterval(-90000).rjISO8601,seenAt:Date.now.rjISO8601,hasImage:true,senderName:"Stern")] + (0..<80).map(older)
    }
    static func drawing() -> UIImage {
        UIGraphicsImageRenderer(size:CGSize(width:600,height:600)).image { context in
            UIColor(red:1,green:0.95,blue:0.93,alpha:1).setFill();context.fill(CGRect(x:0,y:0,width:600,height:600))
            let path=UIBezierPath();path.move(to:CGPoint(x:300,y:470));path.addCurve(to:CGPoint(x:300,y:210),controlPoint1:CGPoint(x:40,y:300),controlPoint2:CGPoint(x:170,y:60));path.addCurve(to:CGPoint(x:300,y:470),controlPoint1:CGPoint(x:430,y:60),controlPoint2:CGPoint(x:560,y:300))
            UIColor.systemPink.setStroke();path.lineWidth=20;path.lineCapStyle = .round;path.stroke()
        }
    }
}
#endif
