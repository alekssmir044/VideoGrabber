#!/bin/bash
# Обновляет файл cookies для YouTube. Важно: удаляем старый файл,
# иначе устаревшие значения SID перезапишут свежие cookies браузера.
set -euo pipefail

COOKIES="$HOME/Library/Application Support/VideoGrabber/cookies.txt"
mkdir -p "$(dirname "$COOKIES")"
rm -f "$COOKIES"

yt-dlp --cookies "$COOKIES" --cookies-from-browser chrome \
  --simulate --no-playlist "https://www.youtube.com"

chmod 600 "$COOKIES"
echo "✅ Cookies обновлены: $COOKIES"
