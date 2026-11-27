#!/bin/bash
# Сборка VideoGrabber.app из исходников.
# Требует: Xcode Command Line Tools (swiftc) и Homebrew.
set -euo pipefail

cd "$(dirname "$0")"

APP="VideoGrabber.app"
BIN="$APP/Contents/MacOS/VideoGrabber"

echo "==> Удаляем старую сборку"
rm -rf "$APP"

echo "==> Создаём структуру .app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Компилируем приложение (AppKit)"
swiftc -O -o "$BIN" Sources/*.swift

echo "==> Копируем Info.plist и иконку"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [ -d Resources/tools ]; then
    echo "==> Копируем зависимости (yt-dlp, ffmpeg, deno) в бандл"
    mkdir -p "$APP/Contents/Resources/tools"
    cp -R Resources/tools/. "$APP/Contents/Resources/tools/"
    chmod +x "$APP"/Contents/Resources/tools/*
    for tool in "$APP"/Contents/Resources/tools/*; do
        codesign --force --sign - "$tool" >/dev/null 2>&1 || true
    done
fi

echo "==> Подписываем локально (ad-hoc)"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "✅ Готово: $(pwd)/$APP"
echo "   Запуск: open \"$APP\""
