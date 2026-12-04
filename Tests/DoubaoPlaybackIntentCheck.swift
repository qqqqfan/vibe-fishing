import Foundation
import RelayCore

@main
struct DoubaoPlaybackIntentCheck {
    static func main() throws {
        let rows = try JSONDecoder().decode([AgentEvent].self, from: FileHandle.standardInput.readDataToEndOfFile())
        var hub = AgentActivityHub()
        var actions: [RelayAction] = []
        for row in rows { actions += hub.consume(row, now: row.timestamp) }
        precondition(actions.filter { $0 == .play || $0 == .pause } == [.play, .pause])
        precondition(!hub.anyRunning)
        print("PASS actual Hook output → running → play once; Stop → completed → pause once")
    }
}
