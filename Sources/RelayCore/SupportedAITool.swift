import Foundation

/// Optional event-only integration: accept one explicitly selected event source.
public enum LocalAgentSource {
    public static func validate(_ input: String) -> String? {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...64).contains(name.utf8.count), name != "doubao", name != "demo",
              name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        return name
    }

    public struct Binding {
        public let source: String
        public private(set) var sessionID: String?
        public private(set) var turnID: String?
        public private(set) var verifiedRound = false
        private var startTime: TimeInterval = -.infinity

        public init(source: String) { self.source = source }

        /// Called only for fresh transitions accepted by the normal event hub.
        public mutating func record(_ event: AgentEvent) {
            guard event.source == source else { return }
            if event.state == .running, event.timestamp >= startTime {
                sessionID = event.sessionID
                turnID = event.turnID
                startTime = event.timestamp
            } else if event.state == .completed, matches(source: event.source, sessionID: event.sessionID), event.turnID == turnID {
                verifiedRound = true
            }
        }

        public func matches(source: String, sessionID: String) -> Bool {
            self.source == source && self.sessionID == sessionID
        }
    }
}

/// The three public desktop integrations and their macOS host identifiers.
public enum SupportedAITool: String, CaseIterable {
    case chatGPT, claudeDesktop, doubaoWork

    public var displayName: String {
        switch self {
        case .chatGPT: return "ChatGPT"
        case .claudeDesktop: return "Claude 桌面版"
        case .doubaoWork: return "豆包工作"
        }
    }

    public var hostBundleIDs: [String] {
        switch self {
        // Some distributions named ChatGPT.app use the Codex desktop bundle ID.
        case .chatGPT: return ["com.openai.chat", "com.openai.ChatGPT", "com.openai.codex"]
        case .claudeDesktop: return ["com.anthropic.claudefordesktop"]
        case .doubaoWork: return [DoubaoControls.workBundleID, DoubaoControls.desktopBundleID]
        }
    }

    public init?(hostBundleID: String) {
        guard let tool = Self.allCases.first(where: { $0.hostBundleIDs.contains(hostBundleID) }) else { return nil }
        self = tool
    }

    public func needsDoubaoSetup(userConfirmed: Bool, verifiedRound: Bool) -> Bool {
        self == .doubaoWork && !userConfirmed && !verifiedRound
    }

    public func acceptsPlayback(source: String, selectedBundleID: String) -> Bool {
        switch self {
        case .chatGPT, .claudeDesktop: return hostBundleIDs.contains(selectedBundleID) && source == "app:" + selectedBundleID
        case .doubaoWork: return source == "doubao"
        }
    }
}
