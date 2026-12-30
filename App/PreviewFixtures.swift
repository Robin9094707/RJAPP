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
        p.batteryLevel=17;p.lowPowerMode=true;p.focused=true;p.networkType="cellular";p.networkDetail="5G";p.motion="Auto";p.speed=14
        p.locationSharing=true;p.latitude=51.2277;p.longitude=6.7735;p.horizontalAccuracy=12;p.locationTimestamp=Date.now.addingTimeInterval(-20).rjISO8601
        p.radioPauseUntil=Date.now.addingTimeInterval(5400).rjISO8601;p.radioPauseMessage="Bin kurz im Kino 🍿";p.appVersion="12.1.0";p.deviceName="iPhone"
        var permissions=PhonePermissions();permissions.outputVolume=0.35;permissions.focusAllowed=true;p.permissions=permissions
        p.audio=AudioPresence(kind:"airpods_pro",name:"AirPods Pro",playing:true,volume:0.55,limit:0.4,limitOn:true);p.music=MusicPresence(title:"Unser Lied",artist:"Die Lieblingsband",source:"Apple Music")
    }
    /// Invented ways through a big city, measured by nobody.
    static func journey(owner: String) -> Journey {
        func at(_ hours: Double) -> String { Date.now.addingTimeInterval(-hours*3600).rjISO8601 }
        func way(_ a: (Double,Double), _ b: (Double,Double), _ from: Double, _ to: Double, _ speed: Double) -> [TrackPoint] {
            (0...24).map { step in let t=Double(step)/24; return TrackPoint(latitude:a.0+(b.0-a.0)*t+sin(t * .pi*2)*0.0024,longitude:a.1+(b.1-a.1)*t+sin(t * .pi)*0.004,accuracy:8,speed:speed*(0.35+sin(t * .pi)*0.8),at:at(from+(to-from)*t)) }
        }
        let home=(51.2277,6.7735),park=(51.2205,6.7990),lake=(51.2560,6.7420)
        return Journey(userID:owner,visits:[
            PlaceVisit(id:"v1",latitude:home.0,longitude:home.1,accuracy:18,name:"Zuhause",arrivedAt:at(20),departedAt:at(7),open:false),
            PlaceVisit(id:"v2",latitude:park.0,longitude:park.1,accuracy:45,name:"Stadtpark",arrivedAt:at(6.4),departedAt:at(4.5),open:false),
            PlaceVisit(id:"v3",latitude:lake.0,longitude:lake.1,accuracy:70,name:"Café am See",arrivedAt:at(4),departedAt:at(0),open:true)],
          trips:[
            Trip(id:"t1",mode:"walk",startedAt:at(7),endedAt:at(6.4),distance:2300,maxSpeed:1.9,startLatitude:home.0,startLongitude:home.1,endLatitude:park.0,endLongitude:park.1,startName:"Zuhause",endName:"Stadtpark",open:false,track:way(home,park,7,6.4,1.4)),
            Trip(id:"t2",mode:"car",startedAt:at(4.5),endedAt:at(4),distance:7400,maxSpeed:22,startLatitude:park.0,startLongitude:park.1,endLatitude:lake.0,endLongitude:lake.1,startName:"Stadtpark",endName:"Café am See",open:false,track:way(park,lake,4.5,4,19))])
    }
    static func notes() -> [LoveNote] {
        [LoveNote(id:"n1",senderID:"partner",targetID:"me",kind:"drawing",signal:nil,caption:"Für dich",createdAt:Date.now.addingTimeInterval(-300).rjISO8601,seenAt:nil,hasImage:true,senderName:"Sonne"),
         LoveNote(id:"n2",senderID:"me",targetID:"partner",kind:"signal",signal:"😘",caption:nil,createdAt:Date.now.addingTimeInterval(-4000).rjISO8601,seenAt:Date.now.rjISO8601,hasImage:false,senderName:"Stern"),
         LoveNote(id:"n3",senderID:"me",targetID:"partner",kind:"drawing",signal:nil,caption:"Bis später",createdAt:Date.now.addingTimeInterval(-90000).rjISO8601,seenAt:Date.now.rjISO8601,hasImage:true,senderName:"Stern")]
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
