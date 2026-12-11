import Foundation

/// A missing Stop alone is not evidence. Require consecutive positive, scoped
/// ready samples; elapsed time in an unreadable window doesn't count.
public struct GeminiReadyGate {
    public typealias Observation = GenerationDetector.Observation
    private var readySince: TimeInterval?, previous: TimeInterval?
    public init() {}
    public static func isPromptHelp(_ help: String?) -> Bool {
        guard let h = help?.lowercased() else { return false }
        let en = "enter your prompt for gemini", cn = "输入给 gemini 的提示"
        return h == en || h.hasPrefix(en + ".") || h == cn || h.hasPrefix(cn + "。")
    }
    public static func isMic(_ label: String) -> Bool {
        let s = ControlVocabulary.normalize(label)
        return ["use microphone", "使用麦克风"].contains { s == $0 || s == $0 + " (⌘d)" || s == $0 + "（⌘d）" }
    }
    public mutating func sample(scoped: Observation?, window: Observation, time: TimeInterval) -> Observation {
        let unknown = Observation(readable: false, stopVisible: false, approvalVisible: false)
        // Explicit activity and approval take precedence over a ready-looking composer.
        let stop = scoped?.stopVisible == true || window.stopVisible
        let approval = scoped?.approvalVisible == true || window.approvalVisible
        if stop || approval {
            readySince = nil; previous = nil
            return Observation(readable: true, stopVisible: stop, approvalVisible: approval)
        }
        // If a future client layout doesn't expose the prompt help, preserve the
        // older, strict fallback (complete window scan and a send/submit button).
        guard (scoped?.readable ?? window.readable) else { readySince = nil; previous = nil; return unknown }
        if let last = previous, time < last || time - last > 1.5 { readySince = nil }
        previous = time
        if readySince == nil { readySince = time }
        guard let start = readySince, time - start >= 2.5 else { return unknown }
        return Observation(readable: true, stopVisible: false, approvalVisible: false)
    }
}
