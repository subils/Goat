#!/bin/bash
# Release build, signed locally for this Mac (ad hoc). The folder ends in .noindex so
# Spotlight never offers this copy instead of the installed app.
#   scripts/local-build.sh            build.noindex/Build/Products/Release/Goat.app
#   scripts/local-build.sh --install  and copy it to /Applications
cd "$(dirname "$0")/.." || exit 1
XCODEGEN=build-tools/bin/xcodegen; [ -x "$XCODEGEN" ] || XCODEGEN=$(command -v xcodegen)
[ -n "$XCODEGEN" ] || { echo "XcodeGen is missing: brew install xcodegen"; exit 1; }
xcodebuild -version >/dev/null 2>&1 || { echo "Xcode is missing. Install it from the App Store and open it once."; exit 1; }
APP=build.noindex/Build/Products/Release/Goat.app
mkdir -p build.noindex; LOG=build.noindex/local-build.log; : > "$LOG"; rm -f build.noindex/local-build.status
echo "Building Goat. The first time takes a few minutes…"
{
  # libghostty compiles a Metal shader; Xcode 26 and later download that compiler apart.
  xcrun metal --version >/dev/null 2>&1 || xcodebuild -downloadComponent MetalToolchain
  "$XCODEGEN" generate &&
  xcodebuild -project HerdrM.xcodeproj -scheme HerdrM -configuration Release -derivedDataPath build.noindex build \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual -skipPackagePluginValidation ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" \
    CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD 2>/dev/null || echo 1)" &&
  # The symbol table is a third of the executable; the .dSYM beside the app keeps it.
  strip -x "$APP/Contents/MacOS/Goat" &&
  codesign --force --deep --sign - "$APP" &&
  codesign --verify --deep --strict "$APP"
} >> "$LOG" 2>&1
code=$?; echo "$code" > build.noindex/local-build.status
if [ "$code" -ne 0 ]; then
  echo "The build failed (log: $LOG)"; grep -E 'error:' "$LOG" | sort -u | head -20; exit "$code"
fi
echo "Built $APP"
[ "$1" = --install ] || exit 0
if pgrep -x Goat >/dev/null; then echo "Quit Goat and run this again to install it."; exit 1; fi
NEW=/Applications/.Goat-new.app; rm -rf "$NEW"
ditto "$APP" "$NEW" && rm -rf /Applications/Goat.app && mv "$NEW" /Applications/Goat.app || exit 1
echo "Installed /Applications/Goat.app"; open /Applications/Goat.app
