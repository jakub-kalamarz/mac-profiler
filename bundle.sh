#!/bin/sh
# Builds Profiler.app (needed for start-at-login and no Dock icon). Usage: ./bundle.sh && open Profiler.app
set -e
cd "$(dirname "$0")"
swift build -c release
rm -rf Profiler.app && mkdir -p Profiler.app/Contents/MacOS
cp .build/release/Profiler Profiler.app/Contents/MacOS/
mkdir -p Profiler.app/Contents/Resources && cp -R .build/release/Profiler_ProfilerCore.bundle Profiler.app/Contents/Resources/ # ECharts for the stats page
cat > Profiler.app/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.profiler</string>
  <key>CFBundleName</key><string>Profiler</string>
  <key>CFBundleExecutable</key><string>Profiler</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force -s - Profiler.app
