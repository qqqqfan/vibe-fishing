import CoreGraphics

/// Exercise the exact event factory without posting any system input.
@main
struct MirrorPointerEventCheck {
    static func main() {
        let location = CGPoint(x: 148, y: 253)
        guard let (down, up) = MirrorPointerEvent.click(at: location) else {
            preconditionFailure("Could not create mirror mouse events")
        }
        precondition(down.type == .leftMouseDown && up.type == .leftMouseUp)
        for event in [down, up] {
            precondition(event.location == location)
            precondition(event.flags.isEmpty)
            precondition(event.getIntegerValueField(.mouseEventClickState) == 1)
            precondition(event.getIntegerValueField(.eventSourceUserData) == MirrorPointerEvent.tag)
        }
        down.flags = [.maskSecondaryFn, .maskCommand, .maskControl, .maskAlternate, .maskShift]
        MirrorPointerEvent.mark(down)
        precondition(down.flags.isEmpty)
        print("PASS mirror playback events are tagged, single-click, modifier-free mouse events")
    }
}
