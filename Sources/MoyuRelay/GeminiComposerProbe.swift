import ApplicationServices
import Foundation
import RelayCore

/// Locate the *prompt* by its static AXHelp (never AXValue or selected text).
/// Read only its adjacent action buttons; neither transcript length nor a stale
/// Copy/Regenerate/Microphone button somewhere else can prove completion.
enum GeminiComposerProbe {
    private static func value(_ node: AXUIElement, _ attr: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(node, attr as CFString, &out) == .success ? out : nil
    }
    private static func children(_ node: AXUIElement) -> [AXUIElement]? {
        value(node, "AXChildren") as? [AXUIElement]
    }
    static func sample(_ window: AXUIElement) -> GenerationDetector.Observation? {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.09
        let skip: Set<String> = ["AXOutline", "AXTable", "AXRow", "AXCell", "AXWebArea", "AXStaticText", "AXImage", "AXButton", "AXMenuButton", "AXHeading", "AXLink", "AXToolbar"]
        var queue = [window], i = 0
        while i < queue.count, i < 180, ProcessInfo.processInfo.systemUptime < deadline {
            let node = queue[i]; i += 1
            guard let role = value(node, "AXRole") as? String else { continue }
            if role == "AXTextArea" || role == "AXTextField" {
                guard GeminiReadyGate.isPromptHelp(value(node, "AXHelp") as? String) else { continue }
                // The input may be wrapped in an AXScrollArea. Do not ascend to
                // the split view / window, which would include unrelated panes.
                var parent = node
                for _ in 0..<2 {
                    guard let raw = value(parent, "AXParent"), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
                    parent = raw as! AXUIElement
                    let r = value(parent, "AXRole") as? String
                    if r == "AXScrollArea" { continue }
                    guard r == "AXGroup", let siblings = children(parent), siblings.count <= 48 else { return nil }
                    var signals = DesktopComposerSignals(), mic = false
                    for button in siblings {
                        guard let kind = value(button, "AXRole") as? String else { return nil }
                        guard kind == "AXButton" || kind == "AXMenuButton" else { continue }
                        let attrs = ["AXEnabled", "AXTitle", "AXDescription", "AXHelp"]
                        var rawValues: CFArray?
                        guard AXUIElementCopyMultipleAttributeValues(button, attrs as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &rawValues) == .success,
                              let fields = rawValues as? [Any], fields.count == 4, let enabled = fields[0] as? Bool else { return nil }
                        for case let label as String in fields.dropFirst() where label.count <= 48 {
                            signals.add(label: label, enabled: enabled, adapter: .chatAX)
                            if enabled && GeminiReadyGate.isMic(label) { mic = true }
                        }
                    }
                    var obs = signals.observation(complete: true)
                    obs.readable = obs.readable || mic
                    return obs
                }
            } else if !skip.contains(role), let descendants = children(node) {
                queue.append(contentsOf: descendants.reversed())
            }
        }
        return nil
    }
}
