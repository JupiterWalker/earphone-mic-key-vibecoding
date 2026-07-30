#!/bin/zsh
set -euo pipefail

project_dir=${0:A:h:h}
check_binary=$(mktemp -d)/gesture-check

swiftc \
    "$project_dir/Sources/HeadsetHotkey/GestureRecognizer.swift" \
    "$project_dir/Sources/HeadsetHotkey/MediaButtonMonitor.swift" \
    "$project_dir/Sources/HeadsetHotkey/ShortcutBinding.swift" \
    "$project_dir/Tests/GestureRecognizerCheck.swift" \
    -framework AppKit \
    -framework IOKit \
    -o "$check_binary"
"$check_binary"
