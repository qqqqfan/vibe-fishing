import AppKit
import ApplicationServices
import RelayCore

/// Opt-in read-only smoke check: run with Gemini open and its prompt idle.
/// Seed a synthetic start; do NOT send a prompt or claim a live end-to-end turn.
@main struct GeminiComposerCheck {
    static func main() {
        guard AXIsProcessTrusted(), let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.GeminiMacOS").first else { print("SKIP: needs an open Gemini and accessibility access"); return }
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), "AXWindows" as CFString, &raw) == .success,
              let windows = raw as? [AXUIElement], let window = windows.first(where: { GeminiComposerProbe.sample($0)?.readable == true }) else { fatalError("No readable Gemini prompt") }
        var gate = GeminiReadyGate(), detector = GenerationDetector()
        let unknown = GenerationDetector.Observation(readable: false, stopVisible: false, approvalVisible: false)
        let start = GenerationDetector.Observation(readable: true, stopVisible: true, approvalVisible: false)
        let t = ProcessInfo.processInfo.systemUptime
        precondition(detector.observe(gate.sample(scoped: start, window: unknown, time: t), at: t) == .running)
        for _ in 0..<12 {
            let now = ProcessInfo.processInfo.systemUptime
            let scoped = GeminiComposerProbe.sample(window)
            if detector.observe(gate.sample(scoped: scoped, window: unknown, time: now), at: now) == .completed {
                print("PASS: real idle composer returned completed after synthetic start; no prompt sent"); return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        fatalError("The live composer did not settle to ready; make sure the selected conversation is idle")
    }
}
