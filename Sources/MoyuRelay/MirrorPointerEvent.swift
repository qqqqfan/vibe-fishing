import CoreGraphics

/// App-generated pointer actions are independent of the live keyboard state.
/// This type never creates or posts keyboard events.
enum MirrorPointerEvent {
    static let tag: Int64 = 0x4D4F5955

    static func click(at location: CGPoint) -> (down: CGEvent, up: CGEvent)? {
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown,
                                 mouseCursorPosition: location, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp,
                               mouseCursorPosition: location, mouseButton: .left) else { return nil }
        for event in [down, up] {
            mark(event)
            event.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        return (down, up)
    }

    static func mark(_ event: CGEvent) {
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: tag)
    }
}
