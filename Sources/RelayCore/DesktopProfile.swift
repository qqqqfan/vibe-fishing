import Foundation

/// Host discovery and turn detection are deliberately independent. A profile is
/// a candidate, not evidence that a chat panel is open or a task is running.
public struct DesktopProfile: Equatable {
    public enum Adapter: Equatable { case legacyAX, chatAX, workbenchAX, doubaoEvents }
    public let bundleID: String
    public let name: String
    public let adapter: Adapter
    public var needsEvidence: Bool { adapter == .chatAX || adapter == .workbenchAX }
    public static let additionalHosts = ["com.google.GeminiMacOS", "com.google.antigravity", "com.google.antigravity-ide"]
    public static let knownIDs = SupportedAITool.allCases.flatMap(\.hostBundleIDs) + additionalHosts

    /// Only application metadata/installation markers; never a window title,
    /// tab URL, active document, process argument or conversation.
    public static func resolve(id: String, name: String, codeWorkbench: Bool = false,
                               shortcutURL: String? = nil) -> Self? {
        guard !id.isEmpty else { return nil }
        if let known = SupportedAITool(hostBundleID: id) {
            return Self(bundleID: id, name: known.displayName, adapter: known == .doubaoWork ? .doubaoEvents : .legacyAX)
        }
        let lower = id.lowercased()
        let adapter: Adapter
        switch lower {
        case "com.google.geminimacos": adapter = .chatAX
        case "com.google.antigravity", "com.google.antigravity-ide": adapter = .workbenchAX
        default:
            if let url = shortcutURL {
                // An installed, dedicated web-app shim, never an ordinary browser.
                guard let components = URLComponents(string: url), components.scheme == "https",
                      components.user == nil, components.password == nil,
                      ["gemini.google.com", "chatgpt.com", "claude.ai"].contains(components.host?.lowercased() ?? "") else { return nil }
                adapter = .chatAX
            } else if codeWorkbench {
                adapter = .workbenchAX
            } else if name.range(of: #"\b(ai chat(bot)?|llm chat|ai assistant)\b|AI 聊天助手|AI 对话助手"#, options: [.regularExpression, .caseInsensitive]) != nil {
                // A product that explicitly identifies itself as a chat client.
                // Never infer this from an arbitrary 'AI' substring or window title.
                adapter = .chatAX
            } else { return nil }
        }
        return Self(bundleID: id, name: name.isEmpty ? id : name, adapter: adapter)
    }

    public func accepts(source: String, session: String, selectedWindow: String) -> Bool {
        if adapter == .doubaoEvents { return source == "doubao" }
        return !selectedWindow.isEmpty && source == "app:" + bundleID && session == selectedWindow
    }
}

/// Short, explicit composer controls. In a multi-purpose IDE an unqualified
/// Stop/Run/Next button may belong to the debugger, not to an agent.
public struct DesktopComposerSignals {
    private var stop = false, approval = false, send = false
    public init() {}
    private static let stopLabels = ["stop generating", "stop generation", "stop response", "stop responding", "stop streaming", "cancel generation", "cancel response", "cancel request", "stop agent", "停止生成", "停止响应", "停止回答", "停止输出", "取消生成", "取消请求", "停止智能体"]
    private static let readyLabels = ["send message", "send prompt", "submit prompt", "submit message", "submit request", "send request", "发送消息", "发送提示", "发送请求", "提交请求", "提交提示"]
    private static let approvalLabels = ["allow once", "allow this time", "approve once", "approve and continue", "允许一次", "仅允许一次", "本次允许", "批准并继续"]
    private static let stopIDs: Set<String> = ["workbench.action.chat.cancel", "chat.cancel", "chat-stop-button", "stop-response-button", "stop-generating-button"]
    private static let sendIDs: Set<String> = ["workbench.action.chat.submit", "chat-submit-button", "send-message-button", "send-prompt-button"]

    public mutating func add(label: String, enabled: Bool, adapter: DesktopProfile.Adapter) {
        let name = ControlVocabulary.normalize(label)
        let chat = adapter == .chatAX
        func matches(_ words: [String]) -> Bool {
            words.contains { name == $0 || name == $0 + " (esc)" || name == $0 + "（esc）" || name == $0 + " (⌘↵)" }
        }
        if enabled && (matches(Self.stopLabels) || (chat && matches(["stop", "停止"]))) { stop = true }
        if enabled && matches(Self.approvalLabels) { approval = true }
        // Empty composers often disable the send button. Its *presence* is
        // evidence of the ready UI, but can never start a turn on its own.
        if matches(Self.readyLabels) || (chat && matches(["send", "submit", "发送", "提交"])) { send = true }
    }
    public mutating func add(identifier: String, enabled: Bool) {
        let id = identifier.lowercased()
        if enabled && Self.stopIDs.contains(id) { stop = true }
        if Self.sendIDs.contains(id) { send = true }
    }
    public func observation(complete: Bool) -> GenerationDetector.Observation {
        .init(readable: stop || approval || (complete && send), stopVisible: stop, approvalVisible: approval)
    }
}
