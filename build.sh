#!/bin/zsh
# Builds Dotork.app and installs it into /Applications (or into $DOTORK_OUT).
set -e
cd "$(dirname "$0")"
out="${DOTORK_OUT:-/Applications}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Dotork.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -O -target arm64-apple-macosx14.0 -o "$app/Contents/MacOS/Dotork" Sources/*.swift
swift assets/make_icon.swift "$tmp/Dotork.iconset"
iconutil -c icns "$tmp/Dotork.iconset" -o "$app/Contents/Resources/Dotork.icns"
cp LICENSE "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.slava.dotork</string>
  <key>CFBundleName</key><string>Dotork</string>
  <key>CFBundleExecutable</key><string>Dotork</string>
  <key>CFBundleIconFile</key><string>Dotork</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>10</string>
  <key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>com.slava.dotork</string><key>CFBundleURLSchemes</key><array><string>dotork</string></array></dict></array>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>uk</string><string>en</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Dotork перемикає темну й світлу тему через System Events. / Dotork switches dark and light mode through System Events.</string>
  <key>NSHumanReadableCopyright</key><string>MIT. Based on Rimshot by millerroman.</string>
</dict></plist>
PLIST
# A stable signature keeps the Accessibility permission across rebuilds. Without the certificate: ad-hoc.
identity="${DOTORK_SIGN_IDENTITY:-Kadr Dev}"
security find-identity -p codesigning | grep -q "\"$identity\"" || identity="-"
codesign --force -s "$identity" "$app"
mkdir -p "$out"
rm -rf "$out/Dotork.app"
ditto "$app" "$out/Dotork.app"
echo "OK: $out/Dotork.app"
