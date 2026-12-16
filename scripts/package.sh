#!/bin/zsh
# Packs Dotork.dmg and Dotork.zip into dist/ (the same build.sh). Does not touch /Applications or the running app.
set -e
cd "${0:A:h}/.."
rm -rf dist; mkdir -p dist/stage
DOTORK_OUT="$PWD/dist/stage" ./build.sh
APP="dist/stage/Dotork.app"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
# The in-app updater installs only releases signed with the certificate listed in Sources/main.swift.
HASH=$(grep -oE '"[0-9a-f]{40}"' Sources/main.swift | tr -d '"' | head -1)
codesign --verify --deep --strict -R="identifier \"com.slava.dotork\" and certificate leaf = H\"$HASH\"" "$APP" || {
  echo "ПОМИЛКА: реліз підписано не тим сертифікатом, оновлювач його не встановить. Збери на Маку, де є «Kadr Dev»." >&2; exit 1; }
"$APP/Contents/MacOS/Dotork" --selftest
mkdir dist/dmg && cp -R "$APP" dist/dmg/ && ln -s /Applications dist/dmg/Applications
hdiutil create -quiet -volname "Dotork $VERSION" -srcfolder dist/dmg -ov -format UDZO dist/Dotork.dmg
ditto -c -k --keepParent "$APP" dist/Dotork.zip
rm -rf dist/stage dist/dmg
echo "OK: dist/Dotork.dmg + dist/Dotork.zip (version $VERSION)"
