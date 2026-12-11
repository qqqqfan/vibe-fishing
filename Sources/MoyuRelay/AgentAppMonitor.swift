import AppKit
import ApplicationServices
import Foundation
import RelayCore

/// Watches every supported desktop AI client window at once and reports whole-turn
/// transitions. It reads only button names (title / description / help) and
/// enabled state. Message text, text fields and static text are never read.
/// All Accessibility IPC runs on a background queue so a slow client cannot
/// stall the interface or the playback sensor.
final class AgentAppMonitor: @unchecked Sendable {
    struct Target: Equatable {
        let pid: pid_t
        let profile: DesktopProfile
        var bundleID: String { profile.bundleID }
        var name: String { profile.name }
    }

    // Refreshed alongside the picker/window inventory; no second allowlist.
    @MainActor var profiles: [String: DesktopProfile] = [:]
    @MainActor private var scanPending = false
    static let sourcePrefix = "app:"

    /// Delivered on the main queue.
    var onEvent: ((AgentEvent) -> Void)?
    var onWindowGone: ((_ source: String, _ sessionID: String) -> Void)?
    var onStatus: ((String) -> Void)?

    private let queue = DispatchQueue(label: "moyu.relay.agent-monitor", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let dataDirectory: URL
    // Queue-confined state.
    private var scanning = false
    private var detectors: [String: GenerationDetector] = [:]
    private var desktopGates: [String: DesktopEvidenceGate] = [:]
    @MainActor private var generation: UInt64 = 0
    private var geminiGates: [String: GeminiReadyGate] = [:]
    private var lastSeen: [String: TimeInterval] = [:]
    private var windowBundles: [String: String] = [:]
    private var webAreas: [String: AXUIElement] = [:]
    private var prepared = Set<pid_t>()
    private var prepareAttempts: [pid_t: TimeInterval] = [:]
    private var vocabulary = ControlVocabulary.standard
    private var extraVocabulary: ControlVocabulary?
    private var vocabularyStamp: Date?
    private var lastVocabularyCheck: TimeInterval = 0
    private var calibrationLabels: [String: String] = [:]
    private var lastStats: TimeInterval = 0
    private var calibration: FileHandle?
    /// Control-name logging, only when the user creates this file for support.
    private var debugLogging = false

    init(dataDirectory: URL) {
        self.dataDirectory = dataDirectory
    }

    deinit { timer?.cancel() }

    var isRunning: Bool { timer != nil }

    @MainActor
    func start() {
        guard timer == nil else { return }
        generation &+= 1
        let session = generation
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + 0.1, repeating: 0.5, leeway: .milliseconds(80))
        source.setEventHandler { [weak self] in
            guard let self, self.generation == session else { return }
            // Collected on the main thread; the scan itself runs on the queue.
            guard !self.scanPending else { return }
            let targets = NSWorkspace.shared.runningApplications.compactMap { app -> Target? in
                guard let id = app.bundleIdentifier, let profile = self.profiles[id], profile.adapter != .doubaoEvents,
                      !app.isTerminated, app.activationPolicy == .regular else { return nil }
                return Target(pid: app.processIdentifier, profile: profile)
            }
            self.scanPending = true
            self.queue.async {
                self.scan(targets, session: session)
                DispatchQueue.main.async { self.scanPending = false }
            }
        }
        timer = source
        source.resume()
    }

    @MainActor
    func stop() {
        generation &+= 1 // invalidate callbacks already queued on main
        timer?.cancel()
        timer = nil
        queue.async {
            self.detectors.removeAll()
            self.desktopGates.removeAll()
            self.geminiGates.removeAll()
            self.lastSeen.removeAll()
            self.windowBundles.removeAll()
            self.webAreas.removeAll()
            self.calibrationLabels.removeAll()
        }
    }

    // MARK: - Queue

    private func scan(_ targets: [Target], session: UInt64) {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        guard AXIsProcessTrusted() else { return }
        let now = ProcessInfo.processInfo.systemUptime
        reloadVocabularyIfNeeded(now)
        let writeStats = now - lastStats >= 60
        if writeStats { lastStats = now }
        var seen = Set<String>()
        for target in targets {
            let app = AXUIElementCreateApplication(target.pid)
            AXUIElementSetMessagingTimeout(app, 0.25)
            if !prepared.contains(target.pid),
               now - (prepareAttempts[target.pid] ?? -.infinity) >= 2 {
                // Chromium-based clients build their accessibility tree only
                // when asked. A freshly launched app often answers
                // "cannot complete"; keep retrying until it succeeds, or the
                // stop button stays invisible and AI start is never detected.
                prepareAttempts[target.pid] = now
                let status = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                if status == .attributeUnsupported {
                    // Some Chromium shells (e.g. ChatGPT/Codex) ignore the
                    // manual flag and only expose web content to
                    // AXEnhancedUserInterface; without it no stop button is seen.
                    let enhanced = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
                    log("prepare \(target.bundleID) pid=\(target.pid) manual=\(status.rawValue) enhanced=\(enhanced.rawValue)")
                    // Any definite answer ends the retries; only "cannot
                    // complete" (app not ready yet) is worth retrying.
                    if enhanced != .cannotComplete { prepared.insert(target.pid) }
                } else {
                    log("prepare \(target.bundleID) pid=\(target.pid) manual=\(status.rawValue)")
                    if status == .success { prepared.insert(target.pid) }
                }
            }
            var raw: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw) == .success,
                  let windows = raw as? [AXUIElement] else { continue }
            for window in windows.prefix(8) {
                AXUIElementSetMessagingTimeout(window, 0.2)
                let key = "\(target.pid):\(CFHash(window))"
                seen.insert(key)
                lastSeen[key] = now
                windowBundles[key] = target.bundleID
                let result = observe(window, key: key, target: target)
                if let signal = result.doubaoSignal, calibrationLabels[key] != signal {
                    calibrationLabels[key] = signal
                    log("signal \(target.bundleID) \(key) \(signal)")
                }
                if writeStats {
                    log("stats \(target.bundleID) \(key) method=\(result.method) nodes=\(result.nodes) buttons=\(result.buttons) ms=\(Int(result.ms)) readable=\(result.observation.readable)")
                }
                var detector = detectors[key] ?? GenerationDetector()
                let sampleTime = ProcessInfo.processInfo.systemUptime
                var observation = result.observation
                if target.bundleID.caseInsensitiveCompare("com.google.GeminiMacOS") != .orderedSame {
                    observation = desktopGates[key, default: DesktopEvidenceGate()].sample(observation, time: sampleTime)
                }
                let change = detector.observe(observation, at: sampleTime)
                detectors[key] = detector
                if let change {
                    let event = AgentEvent(id: UUID().uuidString, source: Self.sourcePrefix + target.bundleID,
                                           sessionID: key, turnID: detector.turnID, state: change,
                                           timestamp: Date().timeIntervalSince1970)
                    log("turn \(target.bundleID) \(key) -> \(change.rawValue)")
                    DispatchQueue.main.async { if self.generation == session { self.onEvent?(event) } }
                }
            }
        }
        // A window that has been gone for a while cannot finish its turn.
        for (key, time) in lastSeen where !seen.contains(key) && now - time > 5 {
            let bundle = windowBundles.removeValue(forKey: key)
            lastSeen[key] = nil
            detectors[key] = nil
            desktopGates[key] = nil
            geminiGates[key] = nil
            webAreas[key] = nil
            calibrationLabels[key] = nil
            if let bundle {
                DispatchQueue.main.async { if self.generation == session { self.onWindowGone?(Self.sourcePrefix + bundle, key) } }
            }
        }
        let alive = Set(targets.map(\.pid))
        prepared = prepared.filter(alive.contains)
        prepareAttempts = prepareAttempts.filter { alive.contains($0.key) }
        let status = targets.isEmpty ? "未检测到 AI 应用"
            : "已检测到 \(Set(targets.map(\.name)).sorted().joined(separator: "、"))"
        DispatchQueue.main.async { if self.generation == session { self.onStatus?(status) } }
    }

    private struct ScanResult {
        var observation = GenerationDetector.Observation(readable: false, stopVisible: false, approvalVisible: false)
        var method = "none"
        var nodes = 0
        var buttons = 0
        var ms = 0.0
        var doubaoSignal: String?
    }

    private func observe(_ window: AXUIElement, key: String, target: Target) -> ScanResult {
        var result = ScanResult()
        let started = ProcessInfo.processInfo.systemUptime
        defer { result.ms = (ProcessInfo.processInfo.systemUptime - started) * 1000 }
        if target.profile.needsEvidence {
            // Native Gemini mixes native and web UI; IDEs may have several
            // web areas. Never use just the first sidebar as proof of completion.
            let scanned = walk(window, searchWebAreas: true, composer: target.profile.adapter)
            result.method = "composer"
            result.nodes = scanned.nodes
            result.buttons = scanned.composerButtons
            result.observation = scanned.signals.observation(complete: scanned.complete)
            if target.bundleID.caseInsensitiveCompare("com.google.GeminiMacOS") == .orderedSame {
                let scoped = GeminiComposerProbe.sample(window)
                result.method = scoped == nil ? "gemini-fallback" : "gemini-prompt"
                result.observation = geminiGates[key, default: GeminiReadyGate()].sample(scoped: scoped, window: result.observation, time: started)
                result.ms = (ProcessInfo.processInfo.systemUptime - started) * 1000
            }
            return result
        }
        if DoubaoControls.supports(target.bundleID) {
            // A shell window can have multiple web areas (sidebar and conversation).
            // Never pin the first one and mistake a sidebar for a completed turn.
            let walked = walk(window, searchWebAreas: true)
            result.method = "doubao-window"
            result.nodes = walked.nodes
            result.buttons = walked.labels.count
            result.observation = DoubaoControls.observation(buttons: walked.labels, complete: walked.complete,
                                                           identifiers: walked.identifiers, extra: extraVocabulary)
            let stopID = walked.identifiers.contains { $0.0 == .stop && $0.1 }
            let sendID = walked.identifiers.contains { $0.0 == .send }
            result.doubaoSignal = "stop=\(result.observation.stopVisible) approval=\(result.observation.approvalVisible) stopID=\(stopID) sendID=\(sendID) ready=\(result.observation.readable && !result.observation.stopVisible && !result.observation.approvalVisible) complete=\(walked.complete)"
            // Only classified state and aggregate counts leave this path.
            return result
        }
        var labels: [(String, Bool)] = []
        var complete = false
        if let area = webAreas[key], let found = searchButtons(in: area) {
            result.method = "search"
            labels = found
            complete = true
        } else {
            let walked = walk(window)
            result.method = "walk"
            result.nodes = walked.nodes
            labels = walked.labels
            complete = walked.complete
            if let area = walked.webArea, let found = searchButtons(in: area) {
                webAreas[key] = area
                result.method = "walk+search"
                labels = found
                complete = true
            }
        }
        result.buttons = labels.count
        var stop = false
        var approval = false
        var names = Set<String>()
        for (label, enabled) in labels {
            let normalized = ControlVocabulary.normalize(label)
            if Self.isControlName(normalized) { names.insert(normalized + (enabled ? "" : "[off]")) }
            guard enabled else { continue }
            if vocabulary.isStop(normalized) { stop = true }
            if vocabulary.isApproval(normalized) { approval = true }
        }
        if debugLogging { recordCalibration(key: key, bundle: target.bundleID, names: names) }
        // Absence of a stop control only counts when the scan was complete.
        result.observation = GenerationDetector.Observation(readable: complete || stop || approval,
                                                            stopVisible: stop, approvalVisible: approval)
        return result
    }

    /// Chromium answers this in one call instead of thousands of tree hops.
    private func searchButtons(in area: AXUIElement) -> [(String, Bool)]? {
        matchingButtons(in: area, requireComplete: true)?.flatMap(Self.buttonLabels)
    }

    private func matchingButtons(in area: AXUIElement, requireComplete: Bool = false, visibleOnly: Bool = false) -> [AXUIElement]? {
        let limit = 600
        let query: [String: Any] = ["AXSearchKey": "AXButtonSearchKey", "AXResultsLimit": limit,
                                    "AXDirection": "AXDirectionNext", "AXVisibleOnly": visibleOnly,
                                    "AXImmediateDescendantsOnly": false]
        var raw: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(area, "AXUIElementsForSearchPredicate" as CFString,
                                                                query as CFDictionary, &raw)
        guard status == .success, let buttons = raw as? [AXUIElement],
              !requireComplete || buttons.count < limit else { return nil }
        return buttons
    }

    private struct Walk {
        var labels: [(String, Bool)] = []
        var identifiers: [(DoubaoControls.Signal, Bool)] = []
        var nodes = 0
        var complete = true
        var signals = DesktopComposerSignals()
        var composerButtons = 0
        var webArea: AXUIElement?
    }

    /// Bounded breadth-first walk, newest content first (composers sit at the end).
    private func walk(_ root: AXUIElement, searchWebAreas: Bool = false, composer: DesktopProfile.Adapter? = nil) -> Walk {
        var walk = Walk()
        let deadline = ProcessInfo.processInfo.systemUptime + 0.08
        var queue: [AXUIElement] = [root]
        var index = 0
        let skip: Set<String> = [kAXStaticTextRole as String, kAXTextAreaRole as String,
                                 kAXTextFieldRole as String, kAXImageRole as String]
        while index < queue.count {
            guard walk.nodes < 3_000, ProcessInfo.processInfo.systemUptime < deadline else {
                walk.complete = false
                break
            }
            let node = queue[index]
            index += 1
            walk.nodes += 1
            let role = Self.string(node, kAXRoleAttribute as String) ?? ""
            if role == "AXWebArea" {
                if searchWebAreas, let buttons = matchingButtons(in: node, requireComplete: true, visibleOnly: composer != nil), !buttons.isEmpty {
                    for button in buttons {
                        if let composer { Self.collectComposerButton(button, adapter: composer, into: &walk) }
                        else { Self.collectDoubaoButton(button, into: &walk) }
                        if ProcessInfo.processInfo.systemUptime >= deadline { walk.complete = false; break }
                    }
                    if ProcessInfo.processInfo.systemUptime >= deadline, index < queue.count {
                        // A busy web area must not turn a temporarily incomplete scan into “done”.
                        walk.complete = false
                    }
                    continue
                }
                if walk.webArea == nil { walk.webArea = node }
            } else if role.isEmpty && searchWebAreas {
                walk.complete = false
            }
            if role == kAXButtonRole as String || role == kAXMenuButtonRole as String {
                if let composer { Self.collectComposerButton(node, adapter: composer, into: &walk) }
                else if searchWebAreas { Self.collectDoubaoButton(node, into: &walk) }
                else { walk.labels += Self.buttonLabels(node) }
            }
            if skip.contains(role) { continue }
            var raw: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(node, kAXChildrenAttribute as CFString, &raw)
            if status == .success, let children = raw as? [AXUIElement] {
                queue.append(contentsOf: children.reversed())
            } else if status != .noValue && status != .attributeUnsupported {
                walk.complete = false
            }
        }
        return walk
    }

    private static func collectComposerButton(_ node: AXUIElement, adapter: DesktopProfile.Adapter, into walk: inout Walk) {
        let attributes = [kAXEnabledAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, "AXIdentifier", "AXDOMIdentifier"]
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(node, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw) == .success,
              let values = raw as? [Any], values.count == attributes.count else { walk.complete = false; return }
        let enabled = values[0] as? Bool ?? true
        walk.composerButtons += 1
        for case let label as String in values[1...3] where !label.isEmpty && label.count <= 48 {
            walk.signals.add(label: label, enabled: enabled, adapter: adapter)
        }
        for case let id as String in values[4...5] where id.count <= 80 {
            walk.signals.add(identifier: id, enabled: enabled)
        }
    }

    private static func collectDoubaoButton(_ node: AXUIElement, into walk: inout Walk) {
        // Batch these AX reads; a busy Chromium window can have hundreds of buttons.
        // Never request AXValue, selected text, or any message body.
        let attributes = [kAXEnabledAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                          kAXHelpAttribute, "AXIdentifier", "AXDOMIdentifier"]
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(node, attributes as CFArray,
                                                    AXCopyMultipleAttributeOptions(rawValue: 0), &raw) == .success,
              let values = raw as? [Any], values.count == attributes.count else {
            walk.complete = false
            return
        }
        let enabled = (values[0] as? Bool) ?? true
        for value in values[1...3] {
            if let label = value as? String, !label.isEmpty, label.count <= 40 {
                walk.labels.append((label, enabled))
            }
        }
        for value in values[4...5] {
            if let id = value as? String, let signal = DoubaoControls.identifierSignal(id) {
                walk.identifiers.append((signal, enabled))
            }
        }
    }

    private static func buttonLabels(_ node: AXUIElement) -> [(String, Bool)] {
        let enabled = bool(node, kAXEnabledAttribute as String) ?? true
        return [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute]
            .compactMap { string(node, $0 as String) }
            .filter { !$0.isEmpty && $0.count <= 40 }
            .map { ($0, enabled) }
    }

    /// Names worth recording for calibration: short and control-like only, so
    /// conversation titles that happen to be buttons are never written down.
    private static let controlPattern = try! NSRegularExpression(
        pattern: "stop|cancel|abort|interrupt|send|submit|allow|approve|deny|reject|run|停止|取消|中止|中断|终止|发送|提交|允许|批准|拒绝|运行")
    private static func isControlName(_ label: String) -> Bool {
        guard label.count <= 24 else { return false }
        return controlPattern.firstMatch(in: label, range: NSRange(label.startIndex..., in: label)) != nil
    }

    private func recordCalibration(key: String, bundle: String, names: Set<String>) {
        let line = names.sorted().joined(separator: " | ")
        guard calibrationLabels[key] != line else { return }
        calibrationLabels[key] = line
        log("controls \(bundle) \(key) [\(line)]")
    }

    private func reloadVocabularyIfNeeded(_ now: TimeInterval) {
        guard now - lastVocabularyCheck >= 10 else { return }
        lastVocabularyCheck = now
        debugLogging = FileManager.default.fileExists(atPath: dataDirectory.appendingPathComponent("debug-controls").path)
        let url = dataDirectory.appendingPathComponent("agent-controls.json")
        let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard stamp != vocabularyStamp else { return }
        vocabularyStamp = stamp
        guard let stamp, let data = try? Data(contentsOf: url),
              let extra = try? JSONDecoder().decode(ControlVocabulary.self, from: data) else {
            extraVocabulary = nil
            vocabulary = .standard
            return
        }
        extraVocabulary = extra
        vocabulary = ControlVocabulary.standard.merged(with: extra)
        log("vocabulary reloaded \(stamp.timeIntervalSince1970) stop=\(extra.stop.count) approval=\(extra.approval.count)")
    }

    /// Local, rotating and content-free: control names, timings and transitions.
    private func log(_ text: String) {
        let url = dataDirectory.appendingPathComponent("agent-monitor.log")
        if calibration == nil {
            try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
            }
            calibration = try? FileHandle(forWritingTo: url)
            _ = try? calibration?.seekToEnd()
        }
        guard let calibration else { return }
        let line = String(format: "%.1f ", Date().timeIntervalSince1970) + text + "\n"
        try? calibration.write(contentsOf: Data(line.utf8))
        if let size = try? calibration.offset(), size > 512 * 1024 {
            try? calibration.close()
            self.calibration = nil
            let previous = dataDirectory.appendingPathComponent("agent-monitor.previous.log")
            try? FileManager.default.removeItem(at: previous)
            try? FileManager.default.moveItem(at: url, to: previous)
        }
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success else { return nil }
        return raw as? String
    }

    private static func point(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success, let raw,
              CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var value = CGPoint.zero
        return AXValueGetValue(raw as! AXValue, .cgPoint, &value) ? value : nil
    }

    private static func size(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success, let raw,
              CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var value = CGSize.zero
        return AXValueGetValue(raw as! AXValue, .cgSize, &value) ? value : nil
    }

    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success else { return nil }
        return raw as? Bool
    }
}
