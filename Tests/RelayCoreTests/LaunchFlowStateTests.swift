import XCTest
@testable import RelayCore

final class LaunchFlowStateTests: XCTestCase {
    func testLocalAgentRequiresMatchingSourceSessionAndTurn() {
        XCTAssertEqual(LocalAgentSource.validate(" my-agent "), "my-agent")
        XCTAssertEqual(LocalAgentSource.validate("codex"), "codex")
        XCTAssertEqual(LocalAgentSource.validate("claude"), "claude")
        for bad in ["", "doubao", "demo", "app:claude", "a; b", String(repeating: "z", count: 65)] {
            XCTAssertNil(LocalAgentSource.validate(bad))
        }
        var binding = LocalAgentSource.Binding(source: "my-agent")
        func event(_ source: String, _ session: String, _ turn: String, _ state: AgentState, _ time: Double) -> AgentEvent {
            AgentEvent(id: "id-\(time)", source: source, sessionID: session, turnID: turn, state: state, timestamp: time)
        }
        binding.record(event("my-agent", "a", "1", .completed, 1))
        XCTAssertFalse(binding.verifiedRound)
        binding.record(event("my-agent", "a", "1", .running, 2))
        XCTAssertTrue(binding.matches(source: "my-agent", sessionID: "a"))
        binding.record(event("my-agent", "b", "2", .running, 3))
        binding.record(event("my-agent", "a", "1", .completed, 4))
        binding.record(event("other", "b", "2", .completed, 5))
        binding.record(event("my-agent", "b", "3", .completed, 6))
        XCTAssertFalse(binding.verifiedRound)
        XCTAssertFalse(binding.matches(source: "my-agent", sessionID: "a"))
        binding.record(event("my-agent", "b", "2", .completed, 7))
        XCTAssertTrue(binding.verifiedRound)
    }

    func testDesktopDiscoveryUsesMetadataNotBrandNames() throws {
        let gemini = try XCTUnwrap(DesktopProfile.resolve(id: "com.google.GeminiMacOS", name: "Gemini"))
        XCTAssertEqual(gemini.adapter, .chatAX)
        for id in ["com.google.antigravity", "com.google.antigravity-ide"] {
            XCTAssertEqual(DesktopProfile.resolve(id: id, name: "IDE")?.adapter, .workbenchAX)
        }
        let new = try XCTUnwrap(DesktopProfile.resolve(id: "test.unlisted", name: "Future Editor", codeWorkbench: true))
        XCTAssertEqual(new.adapter, .workbenchAX)
        XCTAssertTrue(new.accepts(source: "app:test.unlisted", session: "w1", selectedWindow: "w1"))
        XCTAssertFalse(new.accepts(source: "app:test.unlisted", session: "w2", selectedWindow: "w1"))
        XCTAssertFalse(new.accepts(source: "app:other", session: "w1", selectedWindow: "w1"))
        XCTAssertEqual(DesktopProfile.resolve(id: "test.newchat", name: "Orchid AI Chat")?.adapter, .chatAX)
        XCTAssertNil(DesktopProfile.resolve(id: "test.mail", name: "Daily Mail"))
        XCTAssertNil(DesktopProfile.resolve(id: "com.example.browser", name: "Gemini"))
        XCTAssertNil(DesktopProfile.resolve(id: "com.apple.Terminal", name: "Antigravity"))
        XCTAssertEqual(DesktopProfile.resolve(id: "app.pwa", name: "Personal", shortcutURL: "https://gemini.google.com/app")?.adapter, .chatAX)
        for bad in ["http://gemini.google.com", "https://gemini.google.com.example.com", "https://gemini.google.com@other.test"] {
            XCTAssertNil(DesktopProfile.resolve(id: "app.pwa", name: "Gemini", shortcutURL: bad))
        }
        XCTAssertEqual(DesktopProfile.resolve(id: DoubaoControls.workBundleID, name: "Work", codeWorkbench: true)?.adapter, .doubaoEvents)
    }

    func testNewDesktopTurnNeedsPositiveControls() {
        for (stop, submit, adapter) in [("Stop response", "Submit", DesktopProfile.Adapter.chatAX), ("停止回答", "提交", .chatAX), ("Stop generating", "Send message", .workbenchAX)] {
            var detector = GenerationDetector(), busy = DesktopComposerSignals(), waiting = DesktopComposerSignals(), ready = DesktopComposerSignals()
            busy.add(label: stop, enabled: true, adapter: adapter)
            waiting.add(label: "Allow once", enabled: true, adapter: adapter)
            ready.add(label: submit, enabled: false, adapter: adapter)
            XCTAssertNil(detector.observe(ready.observation(complete: true), at: 0))
            XCTAssertEqual(detector.observe(busy.observation(complete: false), at: 1), .running)
            XCTAssertNil(detector.observe(waiting.observation(complete: false), at: 2))
            XCTAssertEqual(detector.observe(waiting.observation(complete: false), at: 2.6), .needsInput)
            XCTAssertEqual(detector.observe(busy.observation(complete: true), at: 3), .running)
            XCTAssertNil(detector.observe(DesktopComposerSignals().observation(complete: true), at: 7))
            XCTAssertNil(detector.observe(ready.observation(complete: false), at: 8))
            XCTAssertEqual(detector.observe(ready.observation(complete: true), at: 9), .completed)
        }
        var editor = DesktopComposerSignals()
        for label in ["Stop", "Cancel", "Next", "Stop debugging", "Send", "停止", "取消"] { editor.add(label: label, enabled: true, adapter: .workbenchAX) }
        editor.add(label: "Stop generating", enabled: false, adapter: .workbenchAX)
        XCTAssertFalse(editor.observation(complete: true).readable)
        editor.add(identifier: "workbench.action.chat.cancel", enabled: true)
        XCTAssertTrue(editor.observation(complete: false).stopVisible)
    }

    func testGeminiCompletionNeedsStablePositiveComposerAfterStart() {
        XCTAssertTrue(GeminiReadyGate.isPromptHelp("输入给 Gemini 的提示。输入 @ 可分享屏幕"))
        XCTAssertTrue(GeminiReadyGate.isPromptHelp("Enter your prompt for Gemini"))
        XCTAssertFalse(GeminiReadyGate.isPromptHelp("Search"))
        XCTAssertTrue(GeminiReadyGate.isMic("使用麦克风"))
        XCTAssertTrue(GeminiReadyGate.isMic("Use microphone"))
        XCTAssertTrue(GeminiReadyGate.isMic("使用麦克风 (⌘D)"))
        XCTAssertTrue(GeminiReadyGate.isMic("Use microphone (⌘D)"))
        XCTAssertFalse(GeminiReadyGate.isMic("使用麦克风录音"))
        XCTAssertFalse(GeminiReadyGate.isMic("Microphone settings"))
        typealias O = GenerationDetector.Observation
        let ready = O(readable: true, stopVisible: false, approvalVisible: false)
        let busy = O(readable: true, stopVisible: true, approvalVisible: false)
        let unknown = O(readable: false, stopVisible: false, approvalVisible: false)
        let wait = O(readable: true, stopVisible: false, approvalVisible: true)
        var gate = GeminiReadyGate(), detector = GenerationDetector()
        func read(_ t: Double, _ input: O?, _ window: O = O(readable: false, stopVisible: false, approvalVisible: false)) -> AgentState? {
            detector.observe(gate.sample(scoped: input, window: window, time: t), at: t)
        }
        for i in 0...6 { XCTAssertNil(read(Double(i)/2, ready)) }
        XCTAssertEqual(read(4, busy), .running)
        XCTAssertNil(read(6, ready)); XCTAssertNil(read(7, ready)); XCTAssertNil(read(8, nil)); XCTAssertNil(read(20, ready))
        XCTAssertNil(read(21, ready, busy))
        XCTAssertNil(read(22, ready, wait)); XCTAssertEqual(read(22.6, ready, wait), .needsInput)
        XCTAssertEqual(read(23, busy), .running)
        XCTAssertNil(read(24, ready)); XCTAssertNil(read(28, ready)); XCTAssertNil(read(29, ready)); XCTAssertNil(read(30, ready))
        XCTAssertEqual(read(30.5, ready), .completed); XCTAssertNil(read(31, ready))
        XCTAssertFalse(gate.sample(scoped: unknown, window: ready, time: 40).readable)
    }

    func testPublicToolAliasesAndSignalIsolation() {
        XCTAssertEqual(SupportedAITool.allCases.map(\.displayName), ["ChatGPT", "Claude 桌面版", "豆包工作"])
        for id in ["com.openai.ChatGPT", "com.openai.chat", "com.openai.codex"] {
            XCTAssertEqual(SupportedAITool(hostBundleID: id), .chatGPT)
            XCTAssertTrue(SupportedAITool.chatGPT.acceptsPlayback(source: "app:" + id, selectedBundleID: id))
            XCTAssertFalse(SupportedAITool.chatGPT.acceptsPlayback(source: "codex", selectedBundleID: id))
        }
        let claudeID = "com.anthropic.claudefordesktop"
        XCTAssertEqual(SupportedAITool(hostBundleID: claudeID), .claudeDesktop)
        XCTAssertNil(SupportedAITool(hostBundleID: "com.apple.Terminal"))
        XCTAssertNil(SupportedAITool(hostBundleID: "com.googlecode.iterm2"))
        XCTAssertTrue(SupportedAITool.claudeDesktop.acceptsPlayback(source: "app:" + claudeID, selectedBundleID: claudeID))
        XCTAssertFalse(SupportedAITool.claudeDesktop.acceptsPlayback(source: "claude", selectedBundleID: claudeID))
        for id in [DoubaoControls.workBundleID, DoubaoControls.desktopBundleID] {
            XCTAssertEqual(SupportedAITool(hostBundleID: id), .doubaoWork)
            XCTAssertTrue(SupportedAITool.doubaoWork.acceptsPlayback(source: "doubao", selectedBundleID: id))
            XCTAssertFalse(SupportedAITool.doubaoWork.acceptsPlayback(source: "app:" + id, selectedBundleID: id))
        }
    }

    func testDoubaoGateUsesSamePolicyWhetherAutoDetectedOrChosen() throws {
        for id in [DoubaoControls.workBundleID, DoubaoControls.desktopBundleID] {
            for decision in [LaunchClientDecision(runningBundleIDs: [id], chosenBundleID: nil),
                             LaunchClientDecision(runningBundleIDs: [], chosenBundleID: id)] {
                XCTAssertEqual(decision, .connect(id))
                let tool = try XCTUnwrap(SupportedAITool(hostBundleID: id))
                var flow = LaunchFlowState()
                let command = try advance(&flow, to: .openAIClient)
                XCTAssertTrue(tool.needsDoubaoSetup(userConfirmed: false, verifiedRound: false))
                XCTAssertTrue(flow.block(command, reason: "Requires manual plug-in installation"))
                XCTAssertEqual(flow.currentStep, .openAIClient)
                XCTAssertFalse(flow.completedSteps.contains(.openAIClient))
                XCTAssertFalse(tool.needsDoubaoSetup(userConfirmed: true, verifiedRound: false))
                XCTAssertFalse(tool.needsDoubaoSetup(userConfirmed: false, verifiedRound: true))
                let retry = try XCTUnwrap(flow.retry())
                XCTAssertEqual(flow.succeed(retry)?.step, .openPhoneMirror)
                XCTAssertFalse(flow.agentEventsVerified)
            }
        }
        for tool in [SupportedAITool.chatGPT, .claudeDesktop] {
            XCTAssertFalse(tool.needsDoubaoSetup(userConfirmed: false, verifiedRound: false))
        }
    }

    func testAIClientChoiceCountsDistinctAppsAndHonorsAnExplicitPick() {
        XCTAssertEqual(LaunchClientDecision(runningBundleIDs: [], chosenBundleID: nil), .chooseInstalled)
        XCTAssertEqual(LaunchClientDecision(runningBundleIDs: ["a", "a"], chosenBundleID: nil), .connect("a"))
        XCTAssertEqual(LaunchClientDecision(runningBundleIDs: ["a", "b", "a"], chosenBundleID: nil), .chooseRunning)
        XCTAssertEqual(LaunchClientDecision(runningBundleIDs: ["a", "b"], chosenBundleID: "b"), .connect("b"))
        XCTAssertEqual(LaunchClientDecision(runningBundleIDs: [], chosenBundleID: "b"), .connect("b"))
    }

    func testRestartingListenerRequiresANewRealEvent() throws {
        var sut = LaunchFlowState()
        let listen = try advance(&sut, to: .startListening)
        _ = sut.succeed(listen)
        XCTAssertTrue(sut.recordAgentEvent())
        sut.resetAgentConnection(isListening: false)
        XCTAssertEqual(sut.agentConnection, .notListening)
        XCTAssertFalse(sut.agentEventsVerified)
        sut.resetAgentConnection(isListening: true)
        XCTAssertEqual(sut.agentConnection, .listeningUnverified)
        XCTAssertFalse(sut.agentEventsVerified)
        XCTAssertTrue(sut.recordAgentEvent())
        XCTAssertTrue(sut.agentEventsVerified)
    }

    private func advance(_ sut: inout LaunchFlowState, to step: LaunchStep) throws -> LaunchStepCommand {
        var command = try XCTUnwrap(sut.pendingCommand ?? sut.begin())
        while command.step != step {
            command = try XCTUnwrap(sut.succeed(command))
        }
        return command
    }

    func testRunsAllStepsInRequiredOrder() throws {
        var sut = LaunchFlowState()
        var command = sut.begin()
        let expected: [LaunchStep] = [.grantPermissions, .openAIClient, .openPhoneMirror,
                                     .openPreferredPhoneApp, .arrangeWindows, .connectPlayback, .startListening]
        for step in expected {
            let current = try XCTUnwrap(command)
            XCTAssertEqual(current.step, step)
            XCTAssertTrue(sut.canExecute(current))
            command = sut.succeed(current)
        }
        XCTAssertNil(command)
        XCTAssertEqual(sut.completedSteps, expected)
        XCTAssertEqual(sut.status, .ready)
        XCTAssertNil(sut.currentStep)
    }

    func testRepeatedBeginIsSingleFlight() throws {
        var sut = LaunchFlowState()
        let command = try XCTUnwrap(sut.begin())
        let generation = sut.generation
        XCTAssertNil(sut.begin())
        XCTAssertNil(sut.begin())
        XCTAssertEqual(sut.pendingCommand, command)
        XCTAssertEqual(sut.generation, generation)
    }

    func testDuplicateSuccessCannotSkipNextStep() throws {
        var sut = LaunchFlowState()
        let first = try XCTUnwrap(sut.begin())
        let second = try XCTUnwrap(sut.succeed(first))
        XCTAssertNil(sut.succeed(first))
        XCTAssertEqual(sut.pendingCommand, second)
        XCTAssertEqual(sut.completedSteps, [.grantPermissions])
    }

    func testOutOfOrderCommandCannotAdvanceFlow() throws {
        var sut = LaunchFlowState()
        let current = try XCTUnwrap(sut.begin())
        let forged = LaunchStepCommand(id: current.id, generation: current.generation, step: .startListening)
        XCTAssertFalse(sut.canExecute(forged))
        XCTAssertNil(sut.succeed(forged))
        XCTAssertEqual(sut.pendingCommand, current)
        XCTAssertEqual(sut.agentConnection, .notListening)
    }

    func testPermissionBlockPreservesOpenedAppsAndRetryStartsAtLayout() throws {
        var sut = LaunchFlowState()
        let layout = try advance(&sut, to: .arrangeWindows)
        XCTAssertTrue(sut.block(layout, reason: "需要辅助功能权限"))
        XCTAssertEqual(sut.status, .blocked)
        XCTAssertEqual(sut.currentStep, .arrangeWindows)
        XCTAssertEqual(sut.blockReason, "需要辅助功能权限")
        XCTAssertEqual(sut.completedSteps, [.grantPermissions, .openAIClient, .openPhoneMirror, .openPreferredPhoneApp])
        let retry = try XCTUnwrap(sut.retry())
        XCTAssertEqual(retry.step, .arrangeWindows)
        XCTAssertFalse(retry.id == layout.id)
        XCTAssertFalse(sut.canExecute(layout))
        XCTAssertTrue(sut.canExecute(retry))
        XCTAssertNil(sut.blockReason)
    }

    func testPhoneUnavailableCannotSkipToPhoneAppOrPlayback() throws {
        var sut = LaunchFlowState()
        let mirror = try advance(&sut, to: .openPhoneMirror)
        XCTAssertTrue(sut.block(mirror, reason: "手机尚未连接"))
        XCTAssertEqual(sut.completedSteps, [.grantPermissions, .openAIClient])
        XCTAssertEqual(sut.currentStep, .openPhoneMirror)
        XCTAssertNil(sut.begin())
        XCTAssertFalse(sut.agentEventsVerified)
    }

    func testPhoneAppRequiresConfirmationBeforeConnectingPlayback() throws {
        var sut = LaunchFlowState()
        let phoneApp = try advance(&sut, to: .openPreferredPhoneApp)
        XCTAssertTrue(sut.block(phoneApp, reason: "已尝试打开抖音，尚未确认当前 App"))
        XCTAssertEqual(sut.currentStep, .openPreferredPhoneApp)
        XCTAssertFalse(sut.completedSteps.contains(.connectPlayback))
        XCTAssertFalse(sut.completedSteps.contains(.startListening))
        let retry = try XCTUnwrap(sut.retry())
        XCTAssertEqual(try XCTUnwrap(sut.succeed(retry)).step, .arrangeWindows)
    }

    func testRepeatedLocalFailureRemainsRetryableWithoutRepeatingEarlierSteps() throws {
        var sut = LaunchFlowState()
        var command = try advance(&sut, to: .connectPlayback)
        let previous = sut.completedSteps
        for attempt in 1...3 {
            XCTAssertTrue(sut.block(command, reason: "播控待确认 \(attempt)"))
            XCTAssertEqual(sut.completedSteps, previous)
            command = try XCTUnwrap(sut.retry())
            XCTAssertEqual(command.step, .connectPlayback)
        }
        XCTAssertEqual(try XCTUnwrap(sut.succeed(command)).step, .startListening)
    }

    func testCancelInvalidatesOldCallbacksAndRestartUsesNewGeneration() throws {
        var sut = LaunchFlowState()
        let old = try advance(&sut, to: .openPhoneMirror)
        sut.cancel()
        XCTAssertEqual(sut.status, .cancelled)
        XCTAssertFalse(sut.canExecute(old))
        XCTAssertNil(sut.succeed(old))
        XCTAssertFalse(sut.block(old, reason: "迟到失败"))
        let fresh = try XCTUnwrap(sut.begin())
        XCTAssertEqual(fresh.step, .grantPermissions)
        XCTAssertFalse(fresh.generation == old.generation)
        XCTAssertEqual(sut.completedSteps, [])
        XCTAssertNil(sut.succeed(old))
        XCTAssertEqual(sut.pendingCommand, fresh)
    }

    func testStaleFailureCannotBlockAReattempt() throws {
        var sut = LaunchFlowState()
        let first = try XCTUnwrap(sut.begin())
        _ = sut.block(first, reason: "尚未找到窗口")
        let retry = try XCTUnwrap(sut.retry())
        XCTAssertFalse(sut.block(first, reason: "旧回调"))
        XCTAssertEqual(sut.status, .running)
        XCTAssertEqual(sut.pendingCommand, retry)
    }

    func testOpeningAIWindowNeverMarksAgentEventsConnected() throws {
        var sut = LaunchFlowState()
        let open = try advance(&sut, to: .openAIClient)
        _ = sut.succeed(open)
        XCTAssertEqual(sut.agentConnection, .notListening)
        XCTAssertFalse(sut.agentEventsVerified)
        XCTAssertFalse(sut.recordAgentEvent())
        XCTAssertEqual(sut.agentConnection, .notListening)
    }

    func testPermissionBlockCannotLaunchAnyApplication() throws {
        var sut = LaunchFlowState()
        let permission = try XCTUnwrap(sut.begin())
        XCTAssertEqual(permission.step, .grantPermissions)
        XCTAssertTrue(sut.block(permission, reason: "需要授权"))
        XCTAssertTrue(sut.completedSteps.isEmpty)
        XCTAssertFalse(sut.recordAgentEvent())
        let retry = try XCTUnwrap(sut.retry())
        XCTAssertEqual(try XCTUnwrap(sut.succeed(retry)).step, .openAIClient)
        XCTAssertNil(sut.succeed(permission))
    }

    func testLocalVideoRouteDoesNotRequirePhoneOrPhoneApp() throws {
        let route: [LaunchStep] = [.grantPermissions, .openAIClient, .connectPlayback, .startListening]
        var sut = LaunchFlowState(steps: route)
        var command = sut.begin()
        for step in route {
            let current = try XCTUnwrap(command)
            XCTAssertEqual(current.step, step)
            command = sut.succeed(current)
        }
        XCTAssertNil(command)
        XCTAssertEqual(sut.completedSteps, route)
        XCTAssertFalse(sut.completedSteps.contains(.openPhoneMirror))
        XCTAssertFalse(sut.agentEventsVerified)
        XCTAssertTrue(sut.recordAgentEvent())
    }

    func testEmptyRouteUsesFullGuidedFlow() throws {
        var sut = LaunchFlowState(steps: [])
        XCTAssertEqual(sut.steps, LaunchStep.allCases)
        XCTAssertEqual(try XCTUnwrap(sut.begin()).step, .grantPermissions)
    }

    func testFinishedStartupIsListeningButUnverifiedUntilRealEvent() throws {
        var sut = LaunchFlowState()
        let listen = try advance(&sut, to: .startListening)
        XCTAssertNil(sut.succeed(listen))
        XCTAssertEqual(sut.status, .ready)
        XCTAssertEqual(sut.agentConnection, .listeningUnverified)
        XCTAssertFalse(sut.agentEventsVerified)
        XCTAssertTrue(sut.recordAgentEvent())
        XCTAssertEqual(sut.agentConnection, .receivingEvents)
        XCTAssertTrue(sut.agentEventsVerified)
        XCTAssertFalse(sut.recordAgentEvent())
    }

    func testRealEventDuringListenerStartupIsNotDowngradedAfterSuccess() throws {
        var sut = LaunchFlowState()
        let listen = try advance(&sut, to: .startListening)
        XCTAssertTrue(sut.recordAgentEvent())
        _ = sut.succeed(listen)
        XCTAssertEqual(sut.agentConnection, .receivingEvents)
        XCTAssertTrue(sut.agentEventsVerified)
    }

    func testListenerFailureClearsPrematureConnectionAndCanRetry() throws {
        var sut = LaunchFlowState()
        let listen = try advance(&sut, to: .startListening)
        _ = sut.recordAgentEvent()
        XCTAssertTrue(sut.block(listen, reason: "客户端事件监听已中断"))
        XCTAssertEqual(sut.agentConnection, .notListening)
        XCTAssertFalse(sut.recordAgentEvent())
        let retry = try XCTUnwrap(sut.retry())
        _ = sut.succeed(retry)
        XCTAssertEqual(sut.agentConnection, .listeningUnverified)
    }

    func testRetryIsOnlyAvailableForBlockedFlowAndReadyBeginIsIdempotent() throws {
        var sut = LaunchFlowState()
        XCTAssertNil(sut.retry())
        let listen = try advance(&sut, to: .startListening)
        XCTAssertNil(sut.retry())
        _ = sut.succeed(listen)
        XCTAssertNil(sut.retry())
        XCTAssertNil(sut.begin())
        sut.cancel()
        XCTAssertNil(sut.retry())
        XCTAssertFalse(sut.recordAgentEvent())
        XCTAssertNil(sut.currentStep)
    }

    func testReadyListenerInterruptionCanRetryButNeedsNewRealEvent() throws {
        var sut = LaunchFlowState()
        let previousListen = try advance(&sut, to: .startListening)
        _ = sut.succeed(previousListen)
        XCTAssertTrue(sut.recordAgentEvent())
        let previousGeneration = sut.generation

        XCTAssertTrue(sut.interrupt(at: .startListening, reason: "事件目录已移走"))
        XCTAssertEqual(sut.generation, previousGeneration + 1)
        XCTAssertEqual(sut.status, .blocked)
        XCTAssertEqual(sut.currentStep, .startListening)
        XCTAssertEqual(sut.blockReason, "事件目录已移走")
        XCTAssertEqual(sut.completedSteps, Array(LaunchStep.allCases.dropLast()))
        XCTAssertNil(sut.pendingCommand)
        XCTAssertEqual(sut.agentConnection, .notListening)
        XCTAssertFalse(sut.agentEventsVerified)
        XCTAssertFalse(sut.recordAgentEvent())
        XCTAssertNil(sut.succeed(previousListen))

        let retry = try XCTUnwrap(sut.retry())
        XCTAssertEqual(retry.step, .startListening)
        XCTAssertFalse(sut.canExecute(previousListen))
        XCTAssertNil(sut.succeed(retry))
        XCTAssertEqual(sut.status, .ready)
        XCTAssertEqual(sut.agentConnection, .listeningUnverified)
        XCTAssertFalse(sut.agentEventsVerified)
        XCTAssertTrue(sut.recordAgentEvent())
        XCTAssertTrue(sut.agentEventsVerified)
    }

    func testPermissionRevocationReturnsToFirstStepAndRejectsOldCallbacks() throws {
        var sut = LaunchFlowState()
        let oldListen = try advance(&sut, to: .startListening)
        XCTAssertTrue(sut.recordAgentEvent())
        let previousGeneration = sut.generation

        XCTAssertTrue(sut.interrupt(at: .grantPermissions, reason: "辅助功能已撤回"))
        XCTAssertEqual(sut.generation, previousGeneration + 1)
        XCTAssertEqual(sut.currentStep, .grantPermissions)
        XCTAssertEqual(sut.completedSteps, [])
        XCTAssertEqual(sut.agentConnection, .notListening)
        XCTAssertFalse(sut.canExecute(oldListen))
        XCTAssertNil(sut.succeed(oldListen))
        XCTAssertFalse(sut.block(oldListen, reason: "迟到监听失败"))
        XCTAssertFalse(sut.recordAgentEvent())
        XCTAssertEqual(sut.blockReason, "辅助功能已撤回")

        let retry = try XCTUnwrap(sut.retry())
        XCTAssertEqual(retry.step, .grantPermissions)
        XCTAssertEqual(try XCTUnwrap(sut.succeed(retry)).step, .openAIClient)
        XCTAssertNil(sut.succeed(oldListen))
    }

    func testInterruptionOfBlockedFlowKeepsOnlyEarlierCompletedSteps() throws {
        var sut = LaunchFlowState()
        let playback = try advance(&sut, to: .connectPlayback)
        XCTAssertTrue(sut.block(playback, reason: "原步骤等待"))
        let previousGeneration = sut.generation

        XCTAssertTrue(sut.interrupt(at: .openPhoneMirror, reason: "镜像已关闭"))
        XCTAssertEqual(sut.generation, previousGeneration + 1)
        XCTAssertEqual(sut.status, .blocked)
        XCTAssertEqual(sut.currentStep, .openPhoneMirror)
        XCTAssertEqual(sut.completedSteps, [.grantPermissions, .openAIClient])
        XCTAssertEqual(sut.blockReason, "镜像已关闭")
        XCTAssertNil(sut.pendingCommand)
        XCTAssertEqual(sut.agentConnection, .notListening)
        XCTAssertEqual(try XCTUnwrap(sut.retry()).step, .openPhoneMirror)
    }

    func testInterruptionNeverRestoresCancelledFlow() throws {
        var sut = LaunchFlowState()
        _ = try advance(&sut, to: .startListening)
        sut.cancel()
        let generation = sut.generation
        let completed = sut.completedSteps

        XCTAssertFalse(sut.interrupt(at: .grantPermissions, reason: "权限变化"))
        XCTAssertFalse(sut.interrupt(at: .startListening, reason: "目录恢复"))
        XCTAssertEqual(sut.generation, generation)
        XCTAssertEqual(sut.status, .cancelled)
        XCTAssertEqual(sut.completedSteps, completed)
        XCTAssertNil(sut.currentStep)
        XCTAssertNil(sut.blockReason)
        XCTAssertNil(sut.retry())
        XCTAssertFalse(sut.recordAgentEvent())
    }

    func testIdleFlowIgnoresInterruption() {
        var sut = LaunchFlowState()
        XCTAssertFalse(sut.interrupt(at: .grantPermissions, reason: "尚未开始"))
        XCTAssertEqual(sut.status, .idle)
        XCTAssertEqual(sut.generation, 0)
        XCTAssertNil(sut.currentStep)
        XCTAssertNil(sut.blockReason)
        XCTAssertEqual(sut.completedSteps, [])
    }

    func testLocalRouteRejectsPhoneInterruptionWithoutLosingConnection() throws {
        let route: [LaunchStep] = [.grantPermissions, .openAIClient, .connectPlayback, .startListening]
        var sut = LaunchFlowState(steps: route)
        let listen = try advance(&sut, to: .startListening)
        _ = sut.succeed(listen)
        XCTAssertTrue(sut.recordAgentEvent())
        let generation = sut.generation

        XCTAssertFalse(sut.interrupt(at: .openPhoneMirror, reason: "不属于当前路线"))
        XCTAssertEqual(sut.generation, generation)
        XCTAssertEqual(sut.status, .ready)
        XCTAssertEqual(sut.completedSteps, route)
        XCTAssertNil(sut.currentStep)
        XCTAssertNil(sut.blockReason)
        XCTAssertTrue(sut.agentEventsVerified)
    }

}
