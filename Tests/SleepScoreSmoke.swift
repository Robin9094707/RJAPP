import Foundation

/// Compiled with the production model, without Xcode project or Simulator.
@main struct SleepScoreSmoke {
    static func main() {
        func near(_ a:Double,_ b:Double,_ gap:Double=0.6) {precondition(abs(a-b)<=gap,"\(a) instead of \(b)")}
        // Length: enough sleep costs nothing, two hours less cost 13 points, a third one brings it beyond 20.
        near(SleepScore.length(minutes:470,target:480),50);near(SleepScore.length(minutes:600,target:480),50)
        near(SleepScore.length(minutes:350,target:480),37);precondition(SleepScore.length(minutes:290,target:480)<30);near(SleepScore.length(minutes:0,target:480),0,0.1)
        near(SleepScore.length(minutes:480,target:480,deep:10,rem:20),40);near(SleepScore.length(minutes:480,target:480,deep:70,rem:110),50)
        // Bedtime: a quarter of an hour is free, one hour later costs 10, two and a half hours cost everything.
        near(SleepScore.bedtime(later:10),30);near(SleepScore.bedtime(later:60),20);near(SleepScore.bedtime(later:150),0);near(SleepScore.bedtime(later:300),0)
        near(SleepScore.bedtime(later:-50),30);near(SleepScore.bedtime(later:-120),28);near(SleepScore.bedtime(later:-600),24)
        // Interruptions: eleven minutes and two times awake are normal, fifty minutes cost ten points.
        near(SleepScore.calm(awake:11,count:2),20);near(SleepScore.calm(awake:50,count:2),10);near(SleepScore.calm(awake:11,count:6),18);near(SleepScore.calm(awake:400,count:40),0)
        // What is missing does not pull the index down.
        precondition(SleepScore.whole(length:50,bedtime:nil,calm:nil)==100);precondition(SleepScore.whole(length:40,bedtime:20,calm:10)==70)
        precondition([40,41,60,61,80,81,95,96].map{SleepLevel($0)}==[.veryLow,.low,.low,.okay,.okay,.high,.high,.veryHigh])

        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(identifier:"Europe/Berlin")!
        let now=calendar.date(from:DateComponents(year:2027,month:1,day:20,hour:8))!
        func night(_ back:Int,late:Double=0,hours:Double=8)->[SleepInput] {
            let start=calendar.date(byAdding:.day,value:-back,to:now)!.addingTimeInterval(-9*3600+late*60),whole=hours*3600
            func part(_ from:Double,_ to:Double,_ stage:SleepStage)->SleepInput {.init(start:start.addingTimeInterval(whole*from),end:start.addingTimeInterval(whole*to),stage:stage,sourceID:"watch",sourceName:"Uhr")}
            return [part(0,0.5,.core),part(0.5,0.65,.deep),part(0.65,0.66,.awake),part(0.66,0.9,.rem),part(0.9,1,.core)]
        }
        // One night alone has an index as well, but says that it is provisional.
        let first=SleepAnalyzer.analyze(night(0),now:now,calendar:calendar)!
        precondition(first.score != nil && first.provisional==true && first.algorithm=="rj_sleep_v3" && first.consistencyPoints==nil)
        // Usual nights, then a late and short one.
        let usual=(1...6).flatMap{night($0)},good=SleepAnalyzer.analyze(usual+night(0),now:now,calendar:calendar)!,bad=SleepAnalyzer.analyze(usual+night(0,late:150,hours:5),now:now,calendar:calendar)!
        precondition(good.provisional==false && good.score!>=96,"\(good.score!)");precondition(bad.score!<=55 && bad.consistencyPoints!<1,"\(bad.score!)")
        // Bedtimes around midnight belong together.
        let around=SleepAnalyzer.analyze((1...6).flatMap{night($0,late:$0%2==0 ? 50:70)}+night(0,late:62),now:now,calendar:calendar)!
        near(around.consistencyPoints!,30,1)
        // Older servers get exactly what they know.
        let old=SleepAnalyzer.analyze(usual+night(0),now:now,calendar:calendar,classic:true)!,text=String(decoding:try! JSONEncoder().encode(old),as:UTF8.self)
        precondition(old.algorithm=="rj_sleep_v2" && !text.contains("provisional") && !text.contains("estimated"))
        precondition(SleepAnalyzer.analyze(night(0),now:now,calendar:calendar,classic:true)!.score==nil)
        print("SleepScoreSmoke: ok")
    }
}
