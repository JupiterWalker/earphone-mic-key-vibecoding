import AppKit
import Foundation

@main
enum GestureRecognizerCheck {
    static func main() {
        var state = GestureStateMachine(
            doubleClickInterval: 0.35,
            longPressDuration: 0.65
        )
        let down = MediaButtonEvent(button: .playPause, phase: .down, isRepeat: false)
        let up = MediaButtonEvent(button: .playPause, phase: .up, isRepeat: false)

        assert(state.handle(down, at: 0).isEmpty)
        assert(state.handle(up, at: 0.1).isEmpty)
        assert(state.flush(at: 0.46) == [.single])

        assert(state.handle(down, at: 1).isEmpty)
        assert(state.handle(up, at: 1.05).isEmpty)
        assert(state.handle(down, at: 1.2).isEmpty)
        assert(state.handle(up, at: 1.25) == [.double])

        assert(state.handle(down, at: 2).isEmpty)
        assert(state.flush(at: 2.66) == [.long])
        assert(state.longPressSent)
        assert(state.pressStartedAt != nil)
        assert(state.handle(up, at: 2.8).isEmpty)
        assert(state.pressStartedAt == nil)

        let next = MediaButtonEvent(button: .next, phase: .down, isRepeat: false)
        let fastForward = MediaButtonEvent(button: .fastForward, phase: .down, isRepeat: false)
        assert(state.handle(next, at: 3) == [.double])
        assert(state.handle(fastForward, at: 4) == [.long])

        let hidDown = MediaButtonMonitor.mediaButtonEvent(usage: 0xCD, value: 1)
        let hidUp = MediaButtonMonitor.mediaButtonEvent(usage: 0xCD, value: 0)
        assert(hidDown?.button == .playPause && hidDown?.phase == .down)
        assert(hidUp?.button == .playPause && hidUp?.phase == .up)
        assert(MediaButtonMonitor.mediaButtonEvent(usage: 0xE9, value: 1) == nil)

        let encodedHoldFn = try! JSONEncoder().encode(ShortcutBinding.holdFn)
        let decodedHoldFn = try! JSONDecoder().decode(
            ShortcutBinding.self,
            from: encodedHoldFn
        )
        assert(decodedHoldFn == .holdFn)
        assert(ShortcutBinding.fnSpace.keyCode == 49)
        assert(
            ShortcutBinding.fnSpace.modifiers
                == NSEvent.ModifierFlags.function.rawValue
        )

        let recognizer = GestureRecognizer()
        var longBegan = 0
        var longEnded = 0
        recognizer.onGesture = { gesture in
            if gesture == .long { longBegan += 1 }
        }
        recognizer.onLongPressEnded = {
            longEnded += 1
        }
        recognizer.receive(down)
        RunLoop.current.run(until: Date().addingTimeInterval(0.7))
        assert(longBegan == 1 && longEnded == 0)
        recognizer.receive(up)
        assert(longEnded == 1)

        print("Gesture recognizer checks passed")
    }
}
