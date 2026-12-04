#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
app="build/通知夹.app"
mkdir -p "$app/Contents/MacOS"
cp App/MacInfo.plist "$app/Contents/Info.plist"
swiftc -parse-as-library -O -target "$(uname -m)-apple-macos14.0" Shared/*.swift App/NoticeApp.swift -o "$app/Contents/MacOS/NoticeReminder"
codesign --force --sign - "$app"
