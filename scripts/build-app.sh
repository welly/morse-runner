#!/usr/bin/env bash
# Builds Morse Runner.app into ./build (universal with Xcode, this Mac only with the Command Line Tools).
# --install also copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Morse Runner.app"
VERSION="${VERSION:-0.2.0}"

# Universal builds need Xcode's build system; with only the Command Line Tools, build for this Mac.
if [[ "$(xcode-select -p)" == *CommandLineTools* ]]; then
    ARCHS=()
    echo "Command Line Tools only: building for $(uname -m) (install Xcode for a universal build)."
else
    ARCHS=(--arch arm64 --arch x86_64)
fi
swift build -c release --product MorseRunnerApp ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/MorseRunnerApp"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MorseRunnerApp"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/Data "$APP/Contents/Resources/Data"
cp LICENSE.md "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Morse Runner</string>
    <key>CFBundleDisplayName</key><string>Morse Runner</string>
    <key>CFBundleIdentifier</key><string>radio.g3ajm.MorseRunner</string>
    <key>CFBundleExecutable</key><string>MorseRunnerApp</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.education</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2004–2016 Alex Shovkoplyas, VE3NEA; © 2022–2026 Morse Runner Community Edition contributors. Mac version by G3AJM, 2026. Mozilla Public License 2.0.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature so Gatekeeper lets it run locally. Use a Developer ID to distribute.
codesign --force --deep --sign - "$APP"
echo "Built: $APP"

if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/Morse Runner.app"
    cp -R "$APP" "$HOME/Applications/"
    echo "Installed: $HOME/Applications/Morse Runner.app"
fi
