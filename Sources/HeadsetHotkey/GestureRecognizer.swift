import Foundation

enum HeadsetGesture: String, CaseIterable {
    case single
    case double
    case long

    var title: String {
        switch self {
        case .single: "单击"
        case .double: "双击"
        case .long: "长按"
        }
    }
}

enum MediaButton: String {
    case playPause
    case next
    case fastForward
    case rewind
}

enum ButtonPhase {
    case down
    case up
}

struct MediaButtonEvent {
    let button: MediaButton
    let phase: ButtonPhase
    let isRepeat: Bool
}

struct GestureStateMachine {
    let doubleClickInterval: TimeInterval
    let longPressDuration: TimeInterval

    private(set) var pressStartedAt: TimeInterval?
    private(set) var pendingTapAt: TimeInterval?
    private(set) var longPressSent = false

    init(doubleClickInterval: TimeInterval = 0.35, longPressDuration: TimeInterval = 0.65) {
        self.doubleClickInterval = doubleClickInterval
        self.longPressDuration = longPressDuration
    }

    mutating func handle(_ event: MediaButtonEvent, at time: TimeInterval) -> [HeadsetGesture] {
        switch event.button {
        case .next:
            guard event.phase == .down, !event.isRepeat else { return [] }
            reset()
            return [.double]
        case .fastForward, .rewind:
            guard event.phase == .down, !event.isRepeat else { return [] }
            reset()
            return [.long]
        case .playPause:
            return handlePlayPause(event, at: time)
        }
    }

    mutating func flush(at time: TimeInterval) -> [HeadsetGesture] {
        if let startedAt = pressStartedAt,
           !longPressSent,
           time - startedAt >= longPressDuration {
            longPressSent = true
            pendingTapAt = nil
            return [.long]
        }

        if let tapAt = pendingTapAt, time - tapAt >= doubleClickInterval {
            pendingTapAt = nil
            return [.single]
        }

        return []
    }

    private mutating func handlePlayPause(
        _ event: MediaButtonEvent,
        at time: TimeInterval
    ) -> [HeadsetGesture] {
        switch event.phase {
        case .down:
            guard pressStartedAt == nil else { return [] }
            pressStartedAt = time
            longPressSent = false
            return []
        case .up:
            guard let startedAt = pressStartedAt else { return [] }
            pressStartedAt = nil

            if longPressSent || time - startedAt >= longPressDuration {
                if !longPressSent {
                    longPressSent = true
                    pendingTapAt = nil
                    return [.long]
                }
                return []
            }

            if let tapAt = pendingTapAt, time - tapAt <= doubleClickInterval {
                pendingTapAt = nil
                return [.double]
            }

            pendingTapAt = time
            return []
        }
    }

    private mutating func reset() {
        pressStartedAt = nil
        pendingTapAt = nil
        longPressSent = false
    }
}

final class GestureRecognizer {
    var onGesture: ((HeadsetGesture) -> Void)?
    var onLongPressEnded: (() -> Void)?

    private var state = GestureStateMachine()
    private var longPressActive = false
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.flush()
        }
    }

    deinit {
        timer?.invalidate()
    }

    func receive(_ event: MediaButtonEvent) {
        let gestures = state.handle(event, at: ProcessInfo.processInfo.systemUptime)
        if gestures.contains(.long) {
            longPressActive = true
        }
        emit(gestures)

        if event.phase == .up, longPressActive {
            longPressActive = false
            onLongPressEnded?()
        }
    }

    private func flush() {
        let gestures = state.flush(at: ProcessInfo.processInfo.systemUptime)
        if gestures.contains(.long) {
            longPressActive = true
        }
        emit(gestures)
    }

    private func emit(_ gestures: [HeadsetGesture]) {
        gestures.forEach { onGesture?($0) }
    }
}
