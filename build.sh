#!/bin/zsh
# Compila MiniStats.swift y lo empaqueta como MiniStats.app
set -e
cd "$(dirname "$0")"
APP=MiniStats.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS
swiftc -O -o $APP/Contents/MacOS/MiniStats MiniStats.swift
cat > $APP/Contents/Info.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>MiniStats</string>
  <key>CFBundleIdentifier</key><string>local.ministats</string>
  <key>CFBundleExecutable</key><string>MiniStats</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign --force --sign - $APP
echo "Listo: $(pwd)/$APP"
