import XCTest
@testable import RelayCore

final class DoubaoControlsTests: XCTestCase {
    private func scan(_ buttons: [(String, Bool)], complete: Bool = true) -> GenerationDetector.Observation {
        DoubaoControls.observation(buttons: buttons, complete: complete)
    }

    func testHookVerificationRequiresMatchingDoubaoStartAndCompletion() {
        func event(_ state: AgentState, source: String = "doubao", session: String = "s1", turn: String = "t1") -> AgentEvent {
            AgentEvent(id: UUID().uuidString, source: source, sessionID: session,
                       turnID: turn, state: state, timestamp: 1)
        }
        var sut = DoubaoControls.HookVerification()
        sut.record(event(.running, source: "codex"))
        sut.record(event(.running, source: "app:com.bot.pc.doubao"))
        sut.record(event(.completed))
        XCTAssertFalse(sut.receivedStart)
        XCTAssertFalse(sut.verifiedRound)
        sut.record(event(.running))
        XCTAssertTrue(sut.receivedStart)
        sut.record(event(.completed, source: "claude"))
        sut.record(event(.completed, session: "s2"))
        sut.record(event(.completed, turn: "older"))
        XCTAssertFalse(sut.verifiedRound)
        sut.record(event(.cancelled))
        sut.record(event(.completed))
        XCTAssertFalse(sut.verifiedRound)
        sut.record(event(.running, turn: "t2"))
        sut.record(event(.completed, turn: "t2"))
        XCTAssertTrue(sut.verifiedRound)
    }

    func testOnlyNativeDoubaoClientsUseTheSpecializedScan() {
        XCTAssertTrue(DoubaoControls.supports("com.bot.pc.doubao"))
        XCTAssertTrue(DoubaoControls.supports("com.work.pc.doubao"))
        XCTAssertFalse(DoubaoControls.supports("com.openai.chat"))
        XCTAssertFalse(DoubaoControls.supports("com.openai.codex"))
        XCTAssertFalse(DoubaoControls.supports("com.google.Chrome"))
    }

    func testWorkRoundEmitsExactlyOneStartAndOneCompletion() {
        var detector = GenerationDetector()
        let sidebar = [("下一步", true), ("停止朗读", true)]
        let done = scan(sidebar + [("发送消息", false)])
        let thinking = scan(sidebar + [("停止思考（Esc）", true)])
        XCTAssertNil(detector.observe(done, at: 0))
        XCTAssertEqual(detector.observe(thinking, at: 1), .running)
        let turn = detector.turnID
        XCTAssertNil(detector.observe(thinking, at: 2))
        XCTAssertNil(detector.observe(scan(sidebar), at: 3))
        XCTAssertNil(detector.observe(done, at: 3.25))
        XCTAssertEqual(detector.observe(done, at: 4.5), .completed)
        XCTAssertEqual(detector.turnID, turn)
        XCTAssertNil(detector.observe(done, at: 5))
    }

    func testIconOnlyControlsFollowTheSameTurnLifecycle() {
        let stop = DoubaoControls.identifierSignal("chatComposerStopButton")
        let send = DoubaoControls.identifierSignal("chat-input-send-button")
        XCTAssertEqual(stop, .stop)
        XCTAssertEqual(send, .send)
        let busy = DoubaoControls.observation(buttons: [], complete: false, identifiers: [(.stop, true)])
        let uncertain = DoubaoControls.observation(buttons: [], complete: false, identifiers: [(.send, false)])
        let ready = DoubaoControls.observation(buttons: [], complete: true, identifiers: [(.send, false)])
        var detector = GenerationDetector()
        XCTAssertNil(detector.observe(ready, at: 0))
        XCTAssertEqual(detector.observe(busy, at: 1), .running)
        let turn = detector.turnID
        XCTAssertNil(detector.observe(uncertain, at: 5))
        XCTAssertEqual(detector.observe(ready, at: 6), .completed)
        XCTAssertEqual(detector.turnID, turn)
        XCTAssertNil(detector.observe(ready, at: 7))
    }

    func testIconIdentifiersDoNotTreatMediaOrGenericButtonsAsAgentState() {
        for label in ["audio-stop-button", "composer-voice-stop", "stop", "file-send", "send", "composer-share-send"] {
            XCTAssertNil(DoubaoControls.identifierSignal(label))
        }
        let disabled = DoubaoControls.observation(buttons: [], complete: true, identifiers: [(.stop, false)])
        XCTAssertFalse(disabled.stopVisible)
        XCTAssertFalse(disabled.readable)
    }

    func testIdleTypingNeverStartsPlayback() {
        var detector = GenerationDetector()
        XCTAssertNil(detector.observe(scan([("发送", false)]), at: 0))
        XCTAssertNil(detector.observe(scan([("发送", true)]), at: 1))
    }

    func testStopApprovalResumeAndEmptyComposer() {
        var detector = GenerationDetector()
        let working = scan([("停止回复（Esc）", true)], complete: false)
        XCTAssertEqual(detector.observe(working, at: 0), .running)
        let waiting = scan([("停止回答", true), ("确认执行", true)])
        XCTAssertNil(detector.observe(waiting, at: 1))
        XCTAssertEqual(detector.observe(waiting, at: 1.5), .needsInput)
        let turn = detector.turnID
        XCTAssertEqual(detector.observe(working, at: 3), .running)
        XCTAssertEqual(detector.turnID, turn)
        let done = scan([("发送 (Enter)", false)])
        XCTAssertNil(detector.observe(done, at: 3.5))
        XCTAssertEqual(detector.observe(done, at: 6.5), .completed)
    }

    func testPartialOrEmptyScanNeverProvesCompletion() {
        var detector = GenerationDetector()
        XCTAssertEqual(detector.observe(scan([("停止生成", true)]), at: 0), .running)
        XCTAssertNil(detector.observe(scan([]), at: 15))
        XCTAssertNil(detector.observe(scan([("发送消息", true)], complete: false), at: 30))
        XCTAssertEqual(detector.state, .running)
    }

    func testNavigationMediaAndDisabledControlsAreNotTurnEvents() {
        let observation = scan([("下一步", true), ("跳过", true), ("停止朗读", true),
                                ("如何停止生成", true), ("停止回复（操作说明）", true),
                                ("允许执行", false), ("停止回复", false), ("发送", true)])
        XCTAssertFalse(observation.stopVisible)
        XCTAssertFalse(observation.approvalVisible)
        XCTAssertTrue(observation.readable)
    }

    func testVocabularyOverridesRemainAdditiveAndScoped() {
        let custom = ControlVocabulary(stop: ["打断本轮"], approval: [])
        let observation = DoubaoControls.observation(buttons: [("打断本轮", true)], complete: false, extra: custom)
        XCTAssertTrue(observation.stopVisible)
        XCTAssertFalse(ControlVocabulary.standard.isStop("停止回复"))
        XCTAssertTrue(ControlVocabulary.standard.isApproval("下一步"))
    }
}
