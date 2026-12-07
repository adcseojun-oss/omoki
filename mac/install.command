#!/bin/bash
# 오목이 맥용 설치 / 업데이트
# 사용법: 터미널에서  bash install.command   (자동 업데이트는 --auto 로 불러요)
cd "$(dirname "$0")" || exit 1
AUTO=0; [ "$1" = "--auto" ] && AUTO=1
say() { [ $AUTO -eq 0 ] && echo "$@"; }
say ""
say "  🐦 오목이 맥용 설치를 시작해요"
say ""

if ! xcrun --find swiftc >/dev/null 2>&1; then
  if [ $AUTO -eq 1 ]; then echo "swiftc 없음"; exit 2; fi
  echo "  먼저 '개발자 도구(Command Line Tools)'가 필요해요."
  echo "  곧 설치 창이 떠요. [설치]를 누르고, 끝나면 이 파일을 다시 실행해 주세요."
  xcode-select --install >/dev/null 2>&1
  exit 1
fi

ARCH="$(uname -m)"
APP="$HOME/Applications/Omoki.app"
VER="$(cat VERSION 2>/dev/null || echo 3.2.0)"
mkdir -p build "$HOME/Applications"

say "  1/4 앱을 만드는 중이에요... (1~2분 걸려요)"
if ! xcrun swiftc -O -target "${ARCH}-apple-macos12.0" -o build/Omoki src/*.swift \
     -framework Cocoa -framework WebKit -framework Carbon -framework Network \
     -framework IOKit -framework JavaScriptCore -framework Security -framework CryptoKit 2> build/errors.txt; then
  echo ""
  echo "  ❌ 앱을 만들지 못했어요. 아래 내용을 복사해서 보내 주세요."
  echo "  (전체 내용은 build/errors.txt 에 있어요)"
  echo "-----------------------------------------"
  grep -E "error:" build/errors.txt | head -30
  echo "-----------------------------------------"
  exit 1
fi

say "  2/4 파일을 넣는 중이에요..."
NEW="$APP.new"
rm -rf "$NEW"
mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources"
cp build/Omoki "$NEW/Contents/MacOS/Omoki"
cp -R res/ui res/sprites res/sounds res/core.js "$NEW/Contents/Resources/"
[ -f res/webapp_url.txt ] && cp res/webapp_url.txt "$NEW/Contents/Resources/"
iconutil -c icns res/Omoki.iconset -o "$NEW/Contents/Resources/Omoki.icns" 2>/dev/null

cat > "$NEW/Contents/Info.plist" <<PLIST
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

say "  3/4 서명하는 중이에요..."
codesign --force --deep -s - "$NEW" >/dev/null 2>&1

say "  4/4 오목이를 깨우는 중이에요..."
pkill -x Omoki >/dev/null 2>&1
sleep 1
rm -rf "$APP"
mv "$NEW" "$APP"
# 예전에 자동 업데이트로 받아 둔 파일은 새 앱이 다 갖고 있으니 지우기
rm -rf "$HOME/Library/Application Support/Omoki/app"
open "$APP"
say ""
say "  ✅ 설치 끝! 화면 아래쪽에 오목이가 나타나요."
say "     빠른 입력 기본 단축키: ⌥ Space (수첩 > 설정에서 바꿀 수 있어요)"
say "     새 버전은 오목이가 알아서 업데이트해요."
say ""
exit 0
