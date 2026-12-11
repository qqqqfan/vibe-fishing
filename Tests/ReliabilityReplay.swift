import Foundation

// Identical synthetic inputs compile against the release and candidate core.
// Nonzero exit in --strict if any invariant fails. No UI or real phone input.
@main struct ReliabilityReplay {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool) { print("\(ok ? "PASS" : "FAIL") \(name)"); if !ok { failures += 1 } }
    static func main() {
        typealias O = GenerationDetector.Observation
        let busy = O(readable:true,stopVisible:true,approvalVisible:false), ready = O(readable:true,stopVisible:false,approvalVisible:false), gap = O(readable:false,stopVisible:false,approvalVisible:false), wait = O(readable:true,stopVisible:true,approvalVisible:true)
        for fixture in ["continuous finish", "transient ready after inaccessible window", "scheduler stall", "interrupted approval", "normal approval and resume"] {
            var d = GenerationDetector()
            #if HARDENED
            var gate = DesktopEvidenceGate()
            #endif
            func feed(_ o: O, _ t: Double) -> AgentState? {
                #if HARDENED
                return d.observe(gate.sample(o, time:t), at:t)
                #else
                return d.observe(o, at:t)
                #endif
            }
            var states = [AgentState](); func step(_ o: O,_ t: Double) { if let s=feed(o,t) {states.append(s)} }
            step(busy,0)
            switch fixture {
            case "continuous finish": for i in 1...8 {step(ready,Double(i)/2)}
            case "transient ready after inaccessible window":step(gap,1);step(gap,3);step(ready,4);step(busy,4.5)
            case "scheduler stall":step(ready,0.5);step(ready,15);step(busy,15.5)
            case "interrupted approval":step(wait,1);step(gap,1.2);step(wait,4);step(busy,4.3)
            default:step(wait,1);step(wait,1.5);step(busy,2)
            }
            let expected:[AgentState] = fixture == "continuous finish" ? [.running,.completed] : fixture == "normal approval and resume" ? [.running,.needsInput,.running] : [.running]
            check("status / " + fixture,states == expected)
        }
        for id in ["com.openai.chat","com.anthropic.claudefordesktop","com.google.GeminiMacOS","com.google.antigravity"] {
            let p=DesktopProfile.resolve(id:id,name:"Test")!;let src="app:"+id
            check("route / " + id,p.accepts(source:src,session:"a",selectedWindow:"a") && !p.accepts(source:src,session:"b",selectedWindow:"a"))
        }
        for fixture in ["sound", "trusted first silent tick", "silence after capture loss", "sound across scheduler stall", "NaN from audio callback", "silent stationary confirmed"] {
            var f=PlaybackSignalFusion(); f.audioTrusted=true
            func sample(_ t: Double,_ audio: Double?,_ load:Double?) { f.ingest(.init(time:t,audioLevelDB:audio,streamLoad:load)) }
            let expected:MirrorPlaybackState
            switch fixture {
            case "sound":sample(0,-18,nil);sample(0.11,-18,nil);expected = .playing
            case "trusted first silent tick": sample(0,-200,nil);expected = .unknown
            case "silence after capture loss":sample(0,-18,nil);sample(0.11,-18,nil);for i in 2...25 {sample(Double(i)/10,nil,nil)};sample(2.6,-200,nil);expected = .unknown
            case "sound across scheduler stall":sample(0,-18,nil);sample(10,-18,nil);expected = .unknown
            case "NaN from audio callback":for i in 0...20 {sample(Double(i)/10,Double.nan,nil)};expected = .unknown
            default:for i in 0...20 {sample(Double(i)/10,-200,10)};expected = .paused
            }
            let observed = f.reading.settling ? MirrorPlaybackState.unknown : f.reading.state
            var toggle=MirrorToggleState();let target:MirrorPlaybackState = expected == .playing ? .paused : .playing
            toggle.request(target,now:100);let command=toggle.observe(observed,epoch:toggle.epoch,now:100.1)
            check("mirror decision / " + fixture,observed == expected && ((command != nil) == (expected != .unknown)))
        }
        // Negative controls on actual toggle core, including delayed/foreign receipts.
        var toggle=MirrorToggleState();toggle.request(.paused,now:0);let cmd=toggle.observe(.playing,epoch:toggle.epoch,now:0.1)!;let old=toggle.epoch
        let posted=toggle.didPost(cmd,now:0.2);_ = toggle.observe(.paused,epoch:old,now:0.3)
        check("mirror command / stale receipt cannot confirm", posted && toggle.state == .unknown)
        _ = toggle.observe(.paused,epoch:toggle.epoch,now:0.4);check("mirror command / matching receipt confirms once",toggle.state == .paused && !toggle.canPost(cmd))
        print("failed scenarios: \(failures)");if failures>0 && CommandLine.arguments.contains("--strict") {exit(1)}
    }
}
