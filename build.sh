#!/bin/zsh
# Builds Snowdrift.app (universal: Apple Silicon + Intel) and Snowdrift.dmg
# Собирает Snowdrift.app (универсальный) и установщик Snowdrift.dmg
set -e
cd "$(dirname "$0")"
VERSION=1.0.0
APP=build/Snowdrift.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $ARCH-apple-macos13.0 Sources/*.swift -o build/Snowdrift-$ARCH
done
lipo -create build/Snowdrift-arm64 build/Snowdrift-x86_64 -output "$APP/Contents/MacOS/Snowdrift"
rm build/Snowdrift-arm64 build/Snowdrift-x86_64

mkdir -p build/AppIcon.iconset
swift Tools/icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf build/AppIcon.iconset

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Snowdrift</string>
  <key>CFBundleDisplayName</key><string>Snowdrift</string>
  <key>CFBundleIdentifier</key><string>io.github.f1m0k.snowdrift</string>
  <key>CFBundleExecutable</key><string>Snowdrift</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 F1m0k. MIT License.</string>
  <key>NSLocationUsageDescription</key><string>Snowdrift checks whether it is snowing outside. Only an approximate location is used.</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>Snowdrift checks whether it is snowing outside. Only an approximate location is used.</string>
</dict></plist>
PLIST
codesign --force --deep -s - "$APP"

# DMG: приложение + ярлык «Программы» для перетаскивания
STAGE=build/dmg
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Snowdrift" -srcfolder "$STAGE" -ov -format UDZO -imagekey zlib-level=9 build/Snowdrift.dmg >/dev/null
rm -rf "$STAGE"
echo "Done: $PWD/build/Snowdrift.dmg"
