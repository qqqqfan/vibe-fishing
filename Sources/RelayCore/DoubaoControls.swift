import Foundation

/// Native Doubao clients only. A navigation button named “Next” is not
/// an approval prompt, and a generic media stop is not a turn signal.
public enum DoubaoControls {
    public static let desktopBundleID = "com.bot.pc.doubao"
    public static let workBundleID = "com.work.pc.doubao"

    public static func supports(_ bundleID: String) -> Bool {
        bundleID == desktopBundleID || bundleID == workBundleID
    }

    private static let stop: Set<String> = ["停止生成", "停止回答", "停止回复", "停止输出", "停止响应", "取消生成", "中止生成", "停止任务", "停止运行", "停止执行", "停止思考", "停止流式传输", "stop generating", "stop responding", "stop response", "stop task", "stop streaming"]
    private static let approval: Set<String> = ["允许一次", "允许本次", "本次允许", "仅允许一次", "始终允许", "允许此操作", "允许执行", "确认执行", "allow once", "allow this time", "always allow", "approve once"]
    private static let send: Set<String> = ["发送", "发送消息", "发送给豆包", "send", "send message"]
    private static let shortcuts = ["esc", "escape", "⎋", "enter", "return", "↵", "⏎", "⌘↵", "⌘enter"]

    private static func name(_ raw: String) -> String {
        let text = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip only an actual shortcut; never match “停止回复（如何设置）”.
        guard let end = text.last, end == ")" || end == "）",
              let start = text.lastIndex(of: end == ")" ? "(" : "（"),
              shortcuts.contains(text[text.index(after: start)..<text.index(before: text.endIndex)].trimmingCharacters(in: .whitespaces)) else { return text }
        return text[..<start].trimmingCharacters(in: .whitespaces)
    }

    public enum Signal: String { case stop, send }

    /// Verification is based on accepted Hook events, never on finding an AX
    /// window, an installed file, or an event from an unrelated client.
    public struct HookVerification {
        public private(set) var receivedStart = false
        public private(set) var verifiedRound = false
        private var startBySession: [String: String] = [:]

        public init() {}

        public mutating func record(_ event: AgentEvent) {
            guard event.source == "doubao" else { return }
            if event.state == .running {
                receivedStart = true
                startBySession[event.sessionID] = event.turnID
            } else if [.completed, .failed, .cancelled].contains(event.state),
                      startBySession[event.sessionID] == event.turnID {
                if event.state == .completed { verifiedRound = true }
                startBySession.removeValue(forKey: event.sessionID)
            }
        }
    }

    /// Semantic IDs for icon-only controls. Match whole tokens and require
    /// composer context for bare verbs; never treat a media stop as generation.
    public static func identifierSignal(_ raw: String) -> Signal? {
        guard raw.count <= 100, !raw.isEmpty else { return nil }
        let words = raw.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1-$2", options: .regularExpression)
            .lowercased().split { !$0.isASCII || (!$0.isLetter && !$0.isNumber) }.map(String.init)
        let parts = Set(words)
        let unrelated: Set<String> = ["audio", "video", "voice", "media", "speech", "record", "recording", "read", "tts", "upload", "file", "share"]
        guard parts.isDisjoint(with: unrelated) else { return nil }
        let inComposer = !parts.isDisjoint(with: ["composer", "input", "chatinput", "prompt", "chatcomposer"])
        let generation = !parts.isDisjoint(with: ["generation", "generating", "response", "reply", "stream", "streaming", "thinking"])
        if !parts.isDisjoint(with: ["stop", "abort", "interrupt"]), inComposer || generation { return .stop }
        if parts.contains("send"), inComposer || parts.contains("message") { return .send }
        if parts.contains("submit"), inComposer { return .send }
        return nil
    }

    /// A disabled send button is normal when the input is empty. Its presence,
    /// not its enabled state, is positive evidence that the composer returned.
    public static func observation(buttons: [(String, Bool)], complete: Bool,
                                   identifiers: [(Signal, Bool)] = [],
                                   extra: ControlVocabulary? = nil) -> GenerationDetector.Observation {
        var working = identifiers.contains { $0.0 == .stop && $0.1 }
        var waiting = false
        var composer = identifiers.contains { $0.0 == .send }
        for (raw, enabled) in buttons {
            let label = name(raw)
            if send.contains(label) { composer = true }
            guard enabled else { continue }
            if stop.contains(label) || extra?.isStop(raw) == true { working = true }
            if approval.contains(label) || extra?.isApproval(raw) == true { waiting = true }
        }
        return .init(readable: working || waiting || (complete && composer),
                     stopVisible: working, approvalVisible: waiting)
    }
}
