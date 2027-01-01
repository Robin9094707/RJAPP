import Foundation

enum SleepStage:String,Codable,CaseIterable,Sendable {
    case awake,rem,core,deep,unspecified,bed
    var title:String {switch self{case .awake:"Wach";case .rem:"REM";case .core:"Kernschlaf";case .deep:"Tiefschlaf";case .unspecified:"Schlaf ohne Phasen";case .bed:"Im Bett"}}
    var asleep:Bool {self != .awake && self != .bed}
    var priority:Int {switch self{case .awake:6;case .deep:5;case .rem:4;case .core:3;case .unspecified:2;case .bed:1}}
}
struct SleepSegment:Codable,Hashable,Identifiable,Sendable {
    var stage:SleepStage
    var startAt:String
    var endAt:String
    var id:String {stage.rawValue+startAt+endAt}
    var start:Date? {SleepDates.date(startAt)}
    var end:Date? {SleepDates.date(endAt)}
    enum CodingKeys:String,CodingKey {case stage;case startAt="start_at",endAt="end_at"}
}
struct SleepNight:Codable,Hashable,Identifiable,Sendable {
    var startAt:String
    var endAt:String
    var totalMinutes:Int
    var remMinutes:Int?
    var coreMinutes:Int?
    var deepMinutes:Int?
    var awakeMinutes:Int?
    var unspecifiedMinutes:Int
    var wakeCount:Int?
    var source:String
    var id:String {startAt}
    var start:Date? {SleepDates.date(startAt)}
    var end:Date? {SleepDates.date(endAt)}
    var efficiency:Double? {guard let start,let end,end>start,awakeMinutes != nil else{return nil};return min(100,Double(totalMinutes)/max(1,end.timeIntervalSince(start)/60)*100)}
    enum CodingKeys:String,CodingKey {case source;case startAt="start_at",endAt="end_at",totalMinutes="total_minutes",remMinutes="rem_minutes",coreMinutes="core_minutes",deepMinutes="deep_minutes",awakeMinutes="awake_minutes",unspecifiedMinutes="unspecified_minutes",wakeCount="wake_count"}
}
struct SleepSummary:Codable,Hashable,Sendable {
    var night:SleepNight
    var segments:[SleepSegment]
    var history:[SleepNight]
    var score:Int?
    var durationPoints:Double
    var consistencyPoints:Double?
    var interruptionPoints:Double?
    var baselineNights:Int
    var targetMinutes:Int
    var algorithm:String="rj_sleep_v2"
    /// Something is still missing (earlier nights or phases), so the index stands on fewer parts.
    var provisional:Bool? = nil
    /// Nobody measured anything: only the times at which the iPhone lay still.
    var estimated:Bool? = nil
    enum CodingKeys:String,CodingKey {case night,segments,history,score,algorithm,provisional,estimated;case durationPoints="duration_points",consistencyPoints="consistency_points",interruptionPoints="interruption_points",baselineNights="baseline_nights",targetMinutes="target_minutes"}
}
struct SleepInput:Sendable {
    var start:Date
    var end:Date
    var stage:SleepStage
    var sourceID:String
    var sourceName:String
}
enum SleepDates {
    static func string(_ date:Date)->String {let f=ISO8601DateFormatter();f.formatOptions=[.withInternetDateTime,.withFractionalSeconds];return f.string(from:date)}
    static func date(_ text:String)->Date? {let f=ISO8601DateFormatter();f.formatOptions=[.withInternetDateTime,.withFractionalSeconds];if let date=f.date(from:text){return date};f.formatOptions=[.withInternetDateTime];return f.date(from:text)}
}
/// A night the way the server hands it to both: everything except the single phases, which come with the opened night.
struct SleepBrief:Codable,Hashable,Identifiable,Sendable {
    var id:String
    var day:String
    var startAt:String
    var endAt:String
    var totalMinutes:Int
    var estimated:Bool?
    var score:Int?
    var remMinutes:Int?,coreMinutes:Int?,deepMinutes:Int?,awakeMinutes:Int?,wakeCount:Int?
    var durationPoints:Double?,consistencyPoints:Double?,interruptionPoints:Double?
    var targetMinutes:Int?,baselineNights:Int?
    var provisional:Bool?
    var source:String?
    var segments:[SleepSegment]?
    var start:Date {SleepDates.date(startAt) ?? .distantPast}
    var end:Date {SleepDates.date(endAt) ?? .distantPast}
    /// The day it belongs to, at noon.
    var date:Date {Calendar.current.date(bySettingHour:12,minute:0,second:0,of:end) ?? end}
    var level:SleepLevel? {score.map{SleepLevel($0)}}
    var length:String {(estimated==true ? "ca. ":"")+SleepText.span(totalMinutes)}
    var clock:String {SleepText.clock(start)+" – "+SleepText.clock(end)}
    enum CodingKeys:String,CodingKey {case id,day,estimated,score,provisional,source,segments;case startAt="start_at",endAt="end_at",totalMinutes="total_minutes",remMinutes="rem_minutes",coreMinutes="core_minutes",deepMinutes="deep_minutes",awakeMinutes="awake_minutes",wakeCount="wake_count",durationPoints="duration_points",consistencyPoints="consistency_points",interruptionPoints="interruption_points",targetMinutes="target_minutes",baselineNights="baseline_nights"}
}
struct SleepState:Codable,Hashable,Sendable {
    struct Person:Codable,Hashable,Sendable {
        var shared=true
        var night:SleepBrief?
        var wokeAt:String?
        var lastNap:SleepTrace?
        enum CodingKeys:String,CodingKey {case shared,night;case wokeAt="woke_at",lastNap="last_nap"}
    }
    var mine=Person(),theirs=Person()
    var share=true,report=true
}
struct SleepHistory:Codable,Hashable,Sendable {
    struct Nap:Codable,Hashable,Identifiable,Sendable {
        var startAt:String,endAt:String,minutes:Int,source:String?
        var id:String {startAt}
        var start:Date {SleepDates.date(startAt) ?? .distantPast}
        var end:Date {SleepDates.date(endAt) ?? .distantPast}
        enum CodingKeys:String,CodingKey {case minutes,source;case startAt="start_at",endAt="end_at"}
    }
    var nights:[SleepBrief],naps:[Nap],first:String?
    /// Who or what began and ended them, newest first. From server 13.18.0 on.
    var log:[SleepTrace]?
}
/// One nap or sleep with the one who began and the one who ended it.
struct SleepTrace:Codable,Hashable,Identifiable,Sendable {
    var kind:String,startAt:String,endAt:String?=nil,startedBy:String,asleepAt:String?=nil,asleepBy:String?=nil,endedBy:String?=nil
    var id:String {startAt}
    var start:Date {SleepDates.date(startAt) ?? .distantPast}
    var end:Date? {endAt.flatMap(SleepDates.date)}
    var fellAsleep:Date? {asleepAt.flatMap(SleepDates.date)}
    var title:String {kind=="rest" ? "Ausruhen":kind=="sleep" ? "Schlaf":"Nickerchen"}
    enum CodingKeys:String,CodingKey {case kind;case startAt="start_at",endAt="end_at",startedBy="started_by",asleepAt="asleep_at",asleepBy="asleep_by",endedBy="ended_by"}
}
/// Words for who or what noticed it.
enum SleepBy {
    static func began(_ by:String?)->String {switch by {case "hand":"Selbst gestartet, am iPhone";case "wrist":"Selbst gestartet, auf der Apple Watch";case "watch":"Von der Apple Watch erkannt";case "phone":"Vom iPhone vermutet";default:"Gestartet"}}
    static func ended(_ by:String?)->String {switch by {case "hand":"Selbst beendet, am iPhone";case "wrist":"Selbst beendet, auf der Apple Watch";case "watch":"Aufwachen von der Apple Watch erkannt";case "phone":"Aufwachen vom iPhone erkannt";case "app":"RJ Love wurde geöffnet";case "health":"Apple Health hat das Ende gemeldet";case "time":"Die Zeit war um";default:"Beendet"}}
    static func asleep(_ by:String?)->String {by=="phone" ? "Vermutlich eingeschlafen, sagt das iPhone":"Eingeschlafen, sagt die Apple Watch"}
    static func symbol(_ by:String?)->String {switch by {case "wrist","watch":"applewatch";case "health":"heart.text.square.fill";case "time":"timer";default:"iphone"}}
}
enum SleepText {
    static func span(_ minutes:Int)->String {minutes<60 ? "\(minutes) Min.":minutes%60==0 ? "\(minutes/60) Std.":"\(minutes/60) Std. \(minutes%60) Min."}
    static func short(_ minutes:Int)->String {minutes<60 ? "\(minutes) min":"\(minutes/60):\(String(format:"%02d",minutes%60)) h"}
    static func clock(_ date:Date)->String {date.formatted(date:.omitted,time:.shortened)}
}
/// The steps Apple uses for its own index since watchOS 26.2.
enum SleepLevel:String,CaseIterable {
    case veryLow,low,okay,high,veryHigh
    init(_ score:Int){self=score>95 ? .veryHigh:score>80 ? .high:score>60 ? .okay:score>40 ? .low:.veryLow}
    var title:String {switch self{case .veryLow:"Sehr niedrig";case .low:"Niedrig";case .okay:"OK";case .high:"Hoch";case .veryHigh:"Sehr hoch"}}
}
/// Apple gives its index to no app. It only says what counts: length 50, usual bedtime 30, interruptions 20.
/// The steps in between are rebuilt from published comparisons, so a few points can differ from the Health app.
enum SleepScore {
    /// Ten minutes less than the goal cost nothing. Two hours less cost 13 points, and every further hour costs more.
    static func length(minutes:Int,target:Int,deep:Int?=nil,rem:Int?=nil)->Double {
        let missing=max(0,Double(target-10-minutes)/60)
        var points=50-5.2*pow(missing,1.32)
        // Little deep sleep or little REM cost up to five points each.
        if let deep,let rem,minutes>=180 {
            points-=5*min(1,max(0,(0.10-Double(deep)/Double(minutes))/0.07))
            points-=5*min(1,max(0,(0.16-Double(rem)/Double(minutes))/0.10))
        }
        return min(50,max(0,points))
    }
    /// `later`: minutes after the usual time, negative when earlier.
    static func bedtime(later:Double)->Double {
        if later<0 {return 30-min(6,max(0,(-later-60)/30))}
        if later<=15 {return 30}
        return max(0,later<=60 ? 30-(later-15)/45*10:20-(later-60)/90*20)
    }
    static func calm(awake:Int,count:Int)->Double {max(0,20-max(0,Double(awake-11)/3.9)-max(0,Double(count-2)/2))}
    /// What is known counts in proportion.
    static func whole(length:Double,bedtime:Double?,calm:Double?)->Int {
        let most=50+(bedtime==nil ? 0:30)+(calm==nil ? 0:20)
        return min(100,max(0,Int(((length+(bedtime ?? 0)+(calm ?? 0))/Double(most)*100).rounded())))
    }
}
enum SleepAnalyzer {
    // One source per night; detailed stages take precedence over coarse/duplicated totals.
    /// `classic`: the calculation of servers before 13.17.0, which accept no other.
    static func analyze(_ input:[SleepInput],targetMinutes:Int=480,now:Date = .now,calendar:Calendar = .current,classic:Bool=false)->SleepSummary? {
        let nights=found(input,now:now)
        // Prefer the latest substantial sleep over a short nap. Keep its actual date visible.
        guard let chosen=nights.firstIndex(where:{$0.0.totalMinutes>=120}) ?? nights.indices.first else{return nil}
        return judge(nights,chosen,targetMinutes:targetMinutes,calendar:calendar,classic:classic)
    }
    /// Every night since `since` with its own index, and the short sleeps of the days.
    static func all(_ input:[SleepInput],since:Date,targetMinutes:Int=480,now:Date = .now,calendar:Calendar = .current)->(nights:[SleepSummary],naps:[SleepNight]) {
        let nights=found(input,now:now),wanted=nights.indices.filter{(nights[$0].0.end ?? .distantPast)>=since}
        return (wanted.filter{nights[$0].0.totalMinutes>=120}.compactMap{judge(nights,$0,targetMinutes:targetMinutes,calendar:calendar,classic:false)},wanted.filter{nights[$0].0.totalMinutes<120}.map{nights[$0].0})
    }
    /// All sleeps, newest first.
    private static func found(_ input:[SleepInput],now:Date)->[(SleepNight,[SleepSegment])] {
        let valid=input.filter{$0.end>$0.start && $0.start<now && $0.end.timeIntervalSince($0.start)<=36*3600}
        let asleep=valid.filter{$0.stage.asleep}.sorted{$0.start<$1.start}
        guard let first=asleep.first else{return []}
        var windows:[(Date,Date)]=[];var window=(first.start,first.end)
        for sample in asleep.dropFirst() {
            if sample.start.timeIntervalSince(window.1)<=3*3600 {window.1=max(window.1,sample.end)}else{windows.append(window);window=(sample.start,sample.end)}
        };windows.append(window)
        var nights:[(SleepNight,[SleepSegment])]=[]
        for (begin,finish) in windows {
            let candidates=valid.filter{$0.end>begin && $0.start<finish}
            let sources=Dictionary(grouping:candidates,by:{$0.sourceID})
            let ordered=sources.keys.sorted {a,b in
                let x=sources[a] ?? [],y=sources[b] ?? []
                let dx=coverage(x.filter{[SleepStage.core,.deep,.rem].contains($0.stage)}),dy=coverage(y.filter{[SleepStage.core,.deep,.rem].contains($0.stage)})
                if (dx>0) != (dy>0) {return dx>0}
                let sx=coverage(x.filter{$0.stage.asleep}),sy=coverage(y.filter{$0.stage.asleep})
                if sx != sy{return sx>sy};return a<b
            }
            guard let key=ordered.first,let samples=sources[key],let source=samples.first else{continue}
            let sleepSamples=samples.filter{$0.stage.asleep}
            guard let start=sleepSamples.map(\.start).min(),let end=sleepSamples.map(\.end).max(),end>start,end.timeIntervalSince(start)<=24*3600 else{continue}
            let clipped=samples.compactMap {x->SleepInput? in var x=x;x.start=max(start,x.start);x.end=min(end,x.end,now);return x.end>x.start ? x:nil}
            let segments=timeline(clipped)
            var totals:[SleepStage:Double]=[:]
            for seg in segments {if let a=seg.start,let b=seg.end {totals[seg.stage,default:0]+=b.timeIntervalSince(a)/60}}
            let detailed=totals.keys.contains{[SleepStage.core,.deep,.rem].contains($0)}
            let hasAwake=detailed || totals[.awake] != nil
            let minutes=Int(totals.filter{$0.key.asleep}.values.reduce(0,+).rounded())
            guard minutes>=15 else{continue}
            let night=SleepNight(startAt:SleepDates.string(start),endAt:SleepDates.string(min(end,now)),totalMinutes:minutes,remMinutes:detailed ? Int((totals[.rem] ?? 0).rounded()):nil,coreMinutes:detailed ? Int((totals[.core] ?? 0).rounded()):nil,deepMinutes:detailed ? Int((totals[.deep] ?? 0).rounded()):nil,awakeMinutes:hasAwake ? Int((totals[.awake] ?? 0).rounded()):nil,unspecifiedMinutes:Int((totals[.unspecified] ?? 0).rounded()),wakeCount:hasAwake ? segments.filter{$0.stage == .awake}.count:nil,source:source.sourceName)
            nights.append((night,segments))
        }
        nights.sort{($0.0.end ?? .distantPast)>($1.0.end ?? .distantPast)}
        return nights
    }
    private static func judge(_ nights:[(SleepNight,[SleepSegment])],_ index:Int,targetMinutes:Int,calendar:Calendar,classic:Bool)->SleepSummary? {
        let chosen=nights[index];guard let onset=chosen.0.start else{return nil}
        var history:[SleepNight]=[];var days=Set<Date>()
        for (night,_) in nights[index...] where (night.end ?? .distantFuture)<onset && night.totalMinutes>=120 {
            guard let end=night.end else{continue}
            let day=calendar.startOfDay(for:end)
            if days.insert(day).inserted {history.append(night)}
            if history.count==13 {break}
        }
        let target=max(240,min(720,targetMinutes))
        let duration=classic ? min(50,max(0,Double(chosen.0.totalMinutes)/Double(target)*50)):SleepScore.length(minutes:chosen.0.totalMinutes,target:target,deep:chosen.0.deepMinutes,rem:chosen.0.remMinutes)
        var consistency:Double?
        if history.count>=3 {
            let angles=history.compactMap(\.start).map{date->Double in let c=calendar.dateComponents([.hour,.minute],from:date);return Double((c.hour ?? 0)*60+(c.minute ?? 0))/1440*2*Double.pi}
            let mean=atan2(angles.map{sin($0)}.reduce(0,+),angles.map{cos($0)}.reduce(0,+))
            let c=calendar.dateComponents([.hour,.minute],from:onset)
            let current=Double((c.hour ?? 0)*60+(c.minute ?? 0))/1440*2*Double.pi
            let difference=atan2(sin(current-mean),cos(current-mean))*1440/(2*Double.pi)
            consistency=classic ? max(0,30*(1-abs(difference)/120)):SleepScore.bedtime(later:difference)
        }
        var interruption:Double?
        if let awake=chosen.0.awakeMinutes,let count=chosen.0.wakeCount,let end=chosen.0.end {
            let fraction=Double(awake)/max(1,end.timeIntervalSince(onset)/60)
            interruption=classic ? max(0,20*(1-min(1,fraction*2+Double(max(0,count-1))*0.04))):SleepScore.calm(awake:awake,count:count)
        }
        if !classic {
            return SleepSummary(night:chosen.0,segments:Array(chosen.1.prefix(300)),history:history,score:SleepScore.whole(length:duration,bedtime:consistency,calm:interruption),durationPoints:duration,consistencyPoints:consistency,interruptionPoints:interruption,baselineNights:history.count,targetMinutes:target,algorithm:"rj_sleep_v3",provisional:consistency==nil || interruption==nil)
        }
        let score=consistency.flatMap{regular in interruption.map{Int((duration+regular+$0).rounded())}}
        return SleepSummary(night:chosen.0,segments:Array(chosen.1.prefix(300)),history:history,score:score,durationPoints:duration,consistencyPoints:consistency,interruptionPoints:interruption,baselineNights:history.count,targetMinutes:target)
    }
    private static func coverage(_ input:[SleepInput])->Double {
        let sorted=input.sorted{$0.start<$1.start};guard var current=sorted.first.map({($0.start,$0.end)}) else{return 0}
        var total=0.0
        for x in sorted.dropFirst(){if x.start<=current.1{current.1=max(current.1,x.end)}else{total+=current.1.timeIntervalSince(current.0);current=(x.start,x.end)}}
        return total+current.1.timeIntervalSince(current.0)
    }
    private static func timeline(_ input:[SleepInput])->[SleepSegment] {
        let times=Array(Set(input.flatMap{[$0.start,$0.end]})).sorted();guard times.count>1 else{return []}
        var output:[SleepSegment]=[]
        for i in 0..<times.count-1 {
            let a=times[i],b=times[i+1]
            guard let selected=input.filter({$0.start<=a && $0.end>=b}).max(by:{$0.stage.priority<$1.stage.priority}) else{continue}
            let start=SleepDates.string(a),end=SleepDates.string(b)
            if let last=output.last,last.stage==selected.stage,last.endAt==start {output[output.count-1].endAt=end}else{output.append(SleepSegment(stage:selected.stage,startAt:start,endAt:end))}
        }
        return output
    }
}
