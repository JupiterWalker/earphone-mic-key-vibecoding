import ApplicationServices
import AppKit
import ServiceManagement
import SwiftUI

@main
struct HeadsetHotkeyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "headphones",
            accessibilityDescription: "Headset Hotkey"
        )
        item.button?.toolTip = "Headset Hotkey"
        item.menu = makeMenu()
        statusItem = item
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(
            withTitle: "启用按键绑定",
            action: #selector(toggleEnabled(_:)),
            keyEquivalent: ""
        )
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "打开设置…",
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        menu.addItem(
            withTitle: "退出",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.item(at: 0)?.state = model.isEnabled ? .on : .off
    }

    @objc private func toggleEnabled(_ sender: NSMenuItem) {
        model.isEnabled.toggle()
        sender.state = model.isEnabled ? .on : .off
    }

    @objc private func showSettings() {
        model.refreshAccessibilityPermission()

        if settingsWindow == nil {
            let content = SettingsView(model: model)
                .frame(width: 430)
                .padding(22)
            let window = NSWindow(contentViewController: NSHostingController(rootView: content))
            window.title = "Headset Hotkey"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.enabled)
            monitor.shouldSuppress = isEnabled && suppressOriginalAction
        }
    }
    @Published var suppressOriginalAction: Bool {
        didSet {
            defaults.set(suppressOriginalAction, forKey: Keys.suppress)
            monitor.shouldSuppress = isEnabled && suppressOriginalAction
        }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
            updateLoginItem()
        }
    }
    @Published var singleShortcut: ShortcutBinding? {
        didSet { save(singleShortcut, key: Keys.single) }
    }
    @Published var doubleShortcut: ShortcutBinding? {
        didSet { save(doubleShortcut, key: Keys.double) }
    }
    @Published var longShortcut: ShortcutBinding? {
        didSet { save(longShortcut, key: Keys.long) }
    }
    @Published private(set) var status = "等待耳机按键"
    @Published private(set) var hasAccessibilityPermission = AXIsProcessTrusted()

    private let defaults = UserDefaults.standard
    private let monitor = MediaButtonMonitor()
    private let recognizer = GestureRecognizer()

    init() {
        isEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
        suppressOriginalAction = defaults.object(forKey: Keys.suppress) as? Bool ?? true
        launchAtLogin = defaults.object(forKey: Keys.launchAtLogin) as? Bool ?? false
        singleShortcut = .fnSpace
        doubleShortcut = Self.load(defaults: defaults, key: Keys.double)
        longShortcut = Self.load(defaults: defaults, key: Keys.long)

        monitor.shouldSuppress = isEnabled && suppressOriginalAction
        monitor.onEvent = { [weak self] event in
            self?.status = "检测到：\(event.button.rawValue)"
            self?.recognizer.receive(event)
        }
        monitor.onAvailabilityChanged = { [weak self] available in
            self?.hasAccessibilityPermission = AXIsProcessTrusted()
            if !available {
                self?.status = "需要“辅助功能”权限"
            }
        }
        monitor.onModeChanged = { [weak self] mode in
            self?.status = mode
        }
        recognizer.onGesture = { [weak self] gesture in
            self?.handle(gesture)
        }
        recognizer.onLongPressEnded = { [weak self] in
            self?.longShortcut?.release()
        }

        refreshAccessibilityPermission()
    }

    func requestAccessibilityPermission() {
        let options = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ] as CFDictionary
        hasAccessibilityPermission = AXIsProcessTrustedWithOptions(options)
        if hasAccessibilityPermission {
            monitor.start()
        }
    }

    func refreshAccessibilityPermission() {
        hasAccessibilityPermission = AXIsProcessTrusted()
        if hasAccessibilityPermission {
            monitor.start()
        } else {
            status = "需要“辅助功能”权限"
        }
    }

    private func handle(_ gesture: HeadsetGesture) {
        status = "已触发：\(gesture.title)"
        guard isEnabled else { return }

        switch gesture {
        case .single: singleShortcut?.perform()
        case .double: doubleShortcut?.perform()
        case .long: longShortcut?.press()
        }
    }

    private func save(_ shortcut: ShortcutBinding?, key: String) {
        guard let shortcut, let data = try? JSONEncoder().encode(shortcut) else {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(data, forKey: key)
    }

    private static func load(defaults: UserDefaults, key: String) -> ShortcutBinding? {
        guard let data = defaults.data(forKey: key) else { return nil }
        guard let shortcut = try? JSONDecoder().decode(ShortcutBinding.self, from: data) else {
            return nil
        }
        return shortcut.specialAction == .holdFn ? .holdFn : shortcut
    }

    private func updateLoginItem() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            status = "登录启动设置失败：\(error.localizedDescription)"
        }
    }

    private enum Keys {
        static let enabled = "enabled"
        static let suppress = "suppressOriginalAction"
        static let launchAtLogin = "launchAtLogin"
        static let single = "singleShortcut"
        static let double = "doubleShortcut"
        static let long = "longShortcut"
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "headphones")
                    .font(.system(size: 28))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Headset Hotkey")
                        .font(.title2.bold())
                    Text(model.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: $model.isEnabled)
                    .labelsHidden()
            }

            Divider()

            fixedBindingRow("单击", value: "Fn + Space")
            bindingRow("双击", shortcut: $model.doubleShortcut)
            bindingRow("长按", shortcut: $model.longShortcut)

            Divider()

            Toggle("阻止原来的播放控制", isOn: $model.suppressOriginalAction)
            Toggle("登录时启动", isOn: $model.launchAtLogin)

            if !model.hasAccessibilityPermission {
                HStack {
                    Text("需要辅助功能权限才能监听耳机并发送快捷键。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("授权") {
                        model.requestAccessibilityPermission()
                    }
                }
            }
        }
    }

    private func bindingRow(
        _ title: String,
        shortcut: Binding<ShortcutBinding?>
    ) -> some View {
        HStack {
            Text(title)
                .frame(width: 48, alignment: .leading)
            Spacer()
            ShortcutRecorder(shortcut: shortcut)
                .frame(width: 180, height: 28)
            Button {
                shortcut.wrappedValue = nil
            } label: {
                Image(systemName: "xmark.circle")
            }
            .buttonStyle(.borderless)
            .disabled(shortcut.wrappedValue == nil)
            .help("清除")
        }
        .frame(height: 32)
    }

    private func fixedBindingRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .frame(width: 48, alignment: .leading)
            Spacer()
            Text(value)
                .frame(width: 180, height: 28)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        }
        .padding(.trailing, 28)
        .frame(height: 32)
    }
}
