# Headset Hotkey

一个简洁的 macOS 菜单栏应用，把有线耳机按钮映射为键盘快捷键。

当前默认行为：

- 单击固定发送 `Fn + Space`，用于切换语音输入。
- 双击和长按可在设置窗口中录制快捷键。
- 可独占 macOS 暴露的 `Audio Headset` HID，阻止原来的播放控制。

## 系统要求

- macOS 13 或更高版本
- Swift 6.2 或包含对应工具链的 Xcode Command Line Tools

## 构建与运行

```sh
./scripts/test-gestures.sh
./scripts/build-app.sh
open dist/HeadsetHotkey.app
```

首次运行后：

1. 点击菜单栏中的耳机图标。
2. 打开设置。
3. 在 `System Settings → Privacy & Security → Accessibility` 中授权。
4. 重新启动应用。

## 使用说明

应用会优先独占系统识别出的有线 `Audio Headset`，以便拦截中心按钮，同时继续转发音量加减。如果无法独占，则回退为普通媒体键监听。

耳机拔出后重新连接时，需要重启应用。应用使用本地临时签名，每次重新构建后可能需要重新授权辅助功能权限。
