import AppKit
import CoreGraphics
import IOKit.hid

final class MediaButtonMonitor {
    var onEvent: ((MediaButtonEvent) -> Void)?
    var onAvailabilityChanged: ((Bool) -> Void)?
    var onModeChanged: ((String) -> Void)?
    var shouldSuppress = true

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var hidDevice: IOHIDDevice?

    func start() {
        guard eventTap == nil, hidDevice == nil else { return }

        if startExclusiveHeadsetMonitor() {
            onModeChanged?("已启用耳机独占模式")
            onAvailabilityChanged?(true)
            return
        }

        let systemDefinedEventType: UInt32 = 14
        let mask = CGEventMask(1) << systemDefinedEventType
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<MediaButtonMonitor>
                    .fromOpaque(userInfo)
                    .takeUnretainedValue()
                return monitor.handle(type: type, event: event)
            },
            userInfo: pointer
        )

        guard let eventTap else {
            onAvailabilityChanged?(false)
            return
        }

        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CGEvent.tapEnable(tap: eventTap, enable: true)
        onModeChanged?("已启用兼容监听模式")
        onAvailabilityChanged?(true)
    }

    func stop() {
        if let hidDevice {
            IOHIDDeviceUnscheduleFromRunLoop(
                hidDevice,
                CFRunLoopGetMain(),
                CFRunLoopMode.commonModes.rawValue
            )
            IOHIDDeviceClose(hidDevice, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        hidDevice = nil

        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
    }

    static func mediaButtonEvent(usage: UInt32, value: Int) -> MediaButtonEvent? {
        guard usage == 0xCD else { return nil }
        return MediaButtonEvent(
            button: .playPause,
            phase: value == 0 ? .up : .down,
            isRepeat: false
        )
    }

    private func startExclusiveHeadsetMonitor() -> Bool {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDDeviceUsagePageKey as String: 0x0C,
            kIOHIDDeviceUsageKey as String: 0x01,
            kIOHIDProductKey as String: "Headset"
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        guard let deviceSet = IOHIDManagerCopyDevices(manager) else { return false }
        var devices = [UnsafeRawPointer?](
            repeating: nil,
            count: CFSetGetCount(deviceSet)
        )
        devices.withUnsafeMutableBufferPointer {
            CFSetGetValues(deviceSet, $0.baseAddress)
        }

        for rawDevice in devices {
            let device = unsafeBitCast(rawDevice, to: IOHIDDevice.self)
            let transport = IOHIDDeviceGetProperty(
                device,
                kIOHIDTransportKey as CFString
            ) as? String
            guard transport == "Audio" else { continue }

            let result = IOHIDDeviceOpen(
                device,
                IOOptionBits(kIOHIDOptionsTypeSeizeDevice)
            )
            guard result == kIOReturnSuccess else { continue }

            IOHIDDeviceRegisterInputValueCallback(
                device,
                { context, _, _, value in
                    guard let context else { return }
                    let monitor = Unmanaged<MediaButtonMonitor>
                        .fromOpaque(context)
                        .takeUnretainedValue()
                    monitor.handleHIDValue(value)
                },
                Unmanaged.passUnretained(self).toOpaque()
            )
            IOHIDDeviceScheduleWithRunLoop(
                device,
                CFRunLoopGetMain(),
                CFRunLoopMode.commonModes.rawValue
            )
            hidDevice = device
            // ponytail: reopen after unplugging; add hot-plug notifications if that becomes common.
            return true
        }

        return false
    }

    private func handleHIDValue(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == 0x0C else { return }

        let usage = IOHIDElementGetUsage(element)
        let integerValue = IOHIDValueGetIntegerValue(value)
        if let mediaEvent = Self.mediaButtonEvent(usage: usage, value: integerValue) {
            onEvent?(mediaEvent)
            return
        }

        switch usage {
        case 0xE9:
            postVolumeKey(keyCode: 0, isDown: integerValue != 0)
        case 0xEA:
            postVolumeKey(keyCode: 1, isDown: integerValue != 0)
        default:
            break
        }
    }

    private func postVolumeKey(keyCode: Int, isDown: Bool) {
        let state = isDown ? 0x0A : 0x0B
        let data1 = (keyCode << 16) | (state << 8)
        let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        )
        event?.cgEvent?.post(tap: .cgSessionEventTap)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard let mediaEvent = decode(event) else {
            return Unmanaged.passUnretained(event)
        }

        DispatchQueue.main.async { [weak self] in
            self?.onEvent?(mediaEvent)
        }

        return shouldSuppress ? nil : Unmanaged.passUnretained(event)
    }

    private func decode(_ event: CGEvent) -> MediaButtonEvent? {
        guard let nsEvent = NSEvent(cgEvent: event),
              nsEvent.type == .systemDefined,
              nsEvent.subtype.rawValue == 8 else {
            return nil
        }

        let data = nsEvent.data1
        let keyCode = Int((data & 0xFFFF_0000) >> 16)
        let keyFlags = Int(data & 0x0000_FFFF)
        let state = (keyFlags & 0xFF00) >> 8
        let phase: ButtonPhase

        switch state {
        case 0x0A: phase = .down
        case 0x0B: phase = .up
        default: return nil
        }

        let button: MediaButton
        switch keyCode {
        case 16: button = .playPause
        case 17: button = .next
        case 19: button = .fastForward
        case 20: button = .rewind
        default: return nil
        }

        return MediaButtonEvent(
            button: button,
            phase: phase,
            isRepeat: keyFlags & 0x1 == 1
        )
    }
}
