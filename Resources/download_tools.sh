#!/bin/bash
# Скачивает автономные yt-dlp / ffmpeg / deno в Resources/tools.
# Нужно только для сборки из исходников — готовый .pkg уже содержит их внутри.
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p tools

curl -fsSL --retry 2 -o tools/yt-dlp \
  https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos

curl -fsSL --retry 2 -o tools/ffmpeg \
  https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1/ffmpeg-darwin-arm64

curl -fsSL --retry 2 -o /tmp/vg-deno.zip \
  https://github.com/denoland/deno/releases/latest/download/deno-aarch64-apple-darwin.zip
rm -rf /tmp/vg-deno-extract
mkdir -p /tmp/vg-deno-extract
unzip -q -o /tmp/vg-deno.zip -d /tmp/vg-deno-extract
cp /tmp/vg-deno-extract/deno tools/deno

chmod +x tools/yt-dlp tools/ffmpeg tools/deno
echo "✅ Зависимости скачаны в $(pwd)/tools"
