#!/bin/bash
# 오목이 맥 앱 만들기 (GitHub Actions 와 install.command 가 같이 씀)
# 사용법: bash mac/scripts/build_app.sh <출력폴더> [arm64 x86_64 ...]
set -e
OUT="$1"; shift || true
ARCHS="${*:-$(uname -m)}"
cd "$(dirname "$0")/.."
mkdir -p build "$OUT"
VER="$(tr -d '[:space:]' < VERSION)"
FW="-framework Cocoa -framework WebKit -framework Carbon -framework Network -framework IOKit -framework JavaScriptCore -framework Security"
BINS=""
for A in $ARCHS; do
  echo "== swiftc $A"
  xcrun swiftc -O -target "${A}-apple-macos12.0" -o "build/Omoki-$A" src/*.swift $FW
  BINS="$BINS build/Omoki-$A"
done
lipo -create -output build/Omoki $BINS
APP="$OUT/Omoki.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/Omoki "$APP/Contents/MacOS/Omoki"
cp -R res/ui res/sprites res/sounds res/core.js "$APP/Contents/Resources/"
[ -f res/webapp_url.txt ] && cp res/webapp_url.txt "$APP/Contents/Resources/"
iconutil -c icns res/Omoki.iconset -o "$APP/Contents/Resources/Omoki.icns" || true
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.omoki.assistant</string>
  <key>CFBundleName</key><string>Omoki</string>
  <key>CFBundleDisplayName</key><string>오목이</string>
  <key>CFBundleExecutable</key><string>Omoki</string>
  <key>CFBundleIconFile</key><string>Omoki</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VER}</string>
  <key>CFBundleVersion</key><string>${VER}</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>구글 연결 도우미(크롬 창)를 작게 숨기는 데 써요.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict>
</plist>
PLIST
# 서명: OMOKI_SIGN_ID 가 있으면 항상 같은 인증서로 (업데이트해도 맥 권한이 유지돼요), 없으면 임시 서명
if [ -n "$OMOKI_SIGN_ID" ]; then
  codesign --force --deep --timestamp=none -s "$OMOKI_SIGN_ID" "$APP"
  codesign -dr - "$APP" 2>&1 | tail -1
else
  codesign --force --deep -s - "$APP"
fi
echo "== built $APP (v$VER, $ARCHS)"
