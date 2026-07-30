import AppKit
import Carbon.HIToolbox
import SwiftUI

struct ShortcutBinding: Codable, Equatable {
    enum SpecialAction: String, Codable {
        case holdFn = "doubleFn"
    }

    let keyCode: UInt16
    let modifiers: UInt
    let displayName: String
    let specialAction: SpecialAction?

    func perform() {
        if specialAction == .holdFn {
            press()
            postFn(isDown: false, after: 0.04)
            return
        }

        let flags = CGEventFlags(rawValue: UInt64(modifiers))
        if flags.contains(.maskSecondaryFn) {
            postFn(isDown: true, after: 0)
            postKey(isDown: true, flags: flags, after: 0.03)
            postKey(isDown: false, flags: flags, after: 0.06)
            postFn(isDown: false, after: 0.09)
            return
        }

        postKeyNow(isDown: true, flags: flags)
        postKeyNow(isDown: false, flags: flags)
    }

    static let holdFn = ShortcutBinding(
        keyCode: 63,
        modifiers: NSEvent.ModifierFlags.function.rawValue,
        displayName: "Fn（按住）",
        specialAction: .holdFn
    )

    static let fnSpace = ShortcutBinding(
        keyCode: UInt16(kVK_Space),
        modifiers: NSEvent.ModifierFlags.function.rawValue,
        displayName: "Fn + Space",
        specialAction: nil
    )

    static func from(_ event: NSEvent) -> ShortcutBinding? {
        guard event.type == .keyDown,
              !modifierKeyCodes.contains(event.keyCode) else {
            return nil
        }

        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return ShortcutBinding(
            keyCode: event.keyCode,
            modifiers: modifiers.rawValue,
            displayName: displayName(keyCode: event.keyCode, modifiers: modifiers),
            specialAction: nil
        )
    }

    func press() {
        if specialAction == .holdFn {
            postFn(isDown: true, after: 0)
        } else {
            perform()
        }
    }

    func release() {
        guard specialAction == .holdFn else { return }
        postFn(isDown: false, after: 0)
    }

    private func postFn(isDown: Bool, after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard let source = CGEventSource(stateID: .hidSystemState),
                  let event = CGEvent(
                    keyboardEventSource: source,
                    virtualKey: 63,
                    keyDown: isDown
                  ) else {
                return
            }
            event.type = .flagsChanged
            event.flags = isDown ? .maskSecondaryFn : []
            event.post(tap: .cghidEventTap)
        }
    }

    private func postKey(
        isDown: Bool,
        flags: CGEventFlags,
        after delay: TimeInterval
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            postKeyNow(isDown: isDown, flags: flags)
        }
    }

    private func postKeyNow(isDown: Bool, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(
                keyboardEventSource: source,
                virtualKey: CGKeyCode(keyCode),
                keyDown: isDown
              ) else {
            return
        }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }

    private static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    private static func displayName(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags
    ) -> String {
        var value = ""
        if modifiers.contains(.control) { value += "⌃" }
        if modifiers.contains(.option) { value += "⌥" }
        if modifiers.contains(.shift) { value += "⇧" }
        if modifiers.contains(.command) { value += "⌘" }
        if modifiers.contains(.function) { value += "fn " }
        value += keyName(keyCode)
        return value
    }

    private static func keyName(_ keyCode: UInt16) -> String {
        let specialKeys: [UInt16: String] = [
            UInt16(kVK_Space): "Space",
            UInt16(kVK_Return): "Return",
            UInt16(kVK_Tab): "Tab",
            UInt16(kVK_Escape): "Esc",
            UInt16(kVK_Delete): "Delete",
            UInt16(kVK_ForwardDelete): "⌦",
            UInt16(kVK_LeftArrow): "←",
            UInt16(kVK_RightArrow): "→",
            UInt16(kVK_UpArrow): "↑",
            UInt16(kVK_DownArrow): "↓"
        ]
        if let special = specialKeys[keyCode] {
            return special
        }

        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawLayout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return "Key \(keyCode)"
        }

        let layoutData = unsafeBitCast(rawLayout, to: CFData.self) as Data
        return layoutData.withUnsafeBytes { bytes -> String in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return "Key \(keyCode)"
            }

            var deadKeyState: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let result = UCKeyTranslate(
                layout,
                keyCode,
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                characters.count,
                &length,
                &characters
            )
            guard result == noErr, length > 0 else {
                return "Key \(keyCode)"
            }
            return String(utf16CodeUnits: characters, count: length).uppercased()
        }
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    @Binding var shortcut: ShortcutBinding?

    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton()
        button.onShortcut = { shortcut = $0 }
        return button
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.title = shortcut?.displayName ?? "录制快捷键"
    }
}

final class RecorderButton: NSButton {
    var onShortcut: ((ShortcutBinding) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        title = "请按快捷键…"
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) {
            window?.makeFirstResponder(nil)
            return
        }
        guard let shortcut = ShortcutBinding.from(event) else { return }
        onShortcut?(shortcut)
        window?.makeFirstResponder(nil)
    }

    override func flagsChanged(with event: NSEvent) {
        guard event.keyCode == 63 || event.modifierFlags.contains(.function) else {
            super.flagsChanged(with: event)
            return
        }
        onShortcut?(.holdFn)
        window?.makeFirstResponder(nil)
    }
}
