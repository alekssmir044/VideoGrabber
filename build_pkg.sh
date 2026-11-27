#!/bin/bash
# Сборка установщика VideoGrabber-1.0.0.pkg (установка в /Applications).
set -euo pipefail

cd "$(dirname "$0")"
VERSION="1.0.0"
STAGE="build/pkgroot"
SCRIPTS="build/scripts"
PKG="build/VideoGrabber-${VERSION}.pkg"

[ -d VideoGrabber.app ] || ./build.sh

echo "==> Готовим структуру пакета"
rm -rf "$STAGE" "$SCRIPTS"
mkdir -p "$STAGE" "$SCRIPTS" build
cp -R VideoGrabber.app "$STAGE/"

cat > "$SCRIPTS/postinstall" <<'EOF'
#!/bin/bash
set -e
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREG" -f /Applications/VideoGrabber.app >/dev/null 2>&1 || true
killall Dock >/dev/null 2>&1 || true
exit 0
EOF
chmod +x "$SCRIPTS/postinstall"

echo "==> Собираем .pkg"
pkgbuild \
  --root "$STAGE" \
  --identifier com.videograbber.app \
  --version "$VERSION" \
  --install-location /Applications \
  --scripts "$SCRIPTS" \
  --ownership recommended \
  "$PKG"

echo "✅ Готово: $(pwd)/$PKG"
ls -lh "$PKG"
