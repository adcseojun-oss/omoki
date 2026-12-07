#!/bin/bash
# 오목이 맥용 설치 / 업데이트
# 사용법: 터미널에서  bash install.command   (또는 이 파일 우클릭 → 열기)
cd "$(dirname "$0")" || exit 1
echo ""
echo "  🐦 오목이 맥용 설치를 시작해요"
echo ""

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "  먼저 '개발자 도구(Command Line Tools)'가 필요해요."
  echo "  곧 설치 창이 떠요. [설치]를 누르고, 끝나면 이 파일을 다시 실행해 주세요."
  xcode-select --install >/dev/null 2>&1
  exit 1
fi

ARCH="$(uname -m)"
APP="$HOME/Applications/Omoki.app"
mkdir -p build "$HOME/Applications"

echo "  1/4 앱을 만드는 중이에요... (1~2분 걸려요)"
if ! xcrun swiftc -O -target "${ARCH}-apple-macos12.0" -o build/Omoki src/*.swift \
     -framework Cocoa -framework WebKit -framework Carbon -framework Network \
     -framework IOKit -framework JavaScriptCore -framework Security 2> build/errors.txt; then
  echo ""
  echo "  ❌ 앱을 만들지 못했어요. 아래 내용을 복사해서 보내 주세요."
  echo "  (전체 내용은 build/errors.txt 에 있어요)"
  echo "-----------------------------------------"
  grep -E "error:" build/errors.txt | head -30
  echo "-----------------------------------------"
  exit 1
fi

echo "  2/4 파일을 넣는 중이에요..."
pkill -x Omoki >/dev/null 2>&1
sleep 1
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/Omoki "$APP/Contents/MacOS/Omoki"
cp -R res/ui res/sprites res/core.js "$APP/Contents/Resources/"
[ -f res/webapp_url.txt ] && cp res/webapp_url.txt "$APP/Contents/Resources/"
iconutil -c icns res/Omoki.iconset -o "$APP/Contents/Resources/Omoki.icns" 2>/dev/null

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
  <key>CFBundleShortVersionString</key><string>3.2.0</string>
  <key>CFBundleVersion</key><string>320</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>구글 연결 도우미(크롬 창)를 작게 숨기는 데 써요.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict>
</plist>
PLIST

echo "  3/4 서명하는 중이에요..."
codesign --force --deep -s - "$APP" >/dev/null 2>&1

echo "  4/4 오목이를 깨우는 중이에요..."
# 로그인 시 자동 실행 경로가 있으면 그대로 둬요
open "$APP"
echo ""
echo "  ✅ 설치 끝! 화면 아래쪽에 오목이가 나타나요."
echo "     빠른 입력 기본 단축키: ⌥ Space (수첩 > 설정에서 바꿀 수 있어요)"
echo "     앱 위치: ~/Applications/Omoki.app"
echo ""
