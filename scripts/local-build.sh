#!/bin/bash
# Local Release build, ad-hoc signed. Never touches /Applications.
# The high build number keeps Sparkle from replacing it with the published app.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build; LOG=build/local-build.log; : > "$LOG"; rm -f build/local-build.status
{
  xcrun metal --version >/dev/null 2>&1 || xcodebuild -downloadComponent MetalToolchain
  build-tools/bin/xcodegen generate &&
  xcodebuild -project HerdrM.xcodeproj -scheme HerdrM -configuration Release -derivedDataPath build build \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual -skipPackagePluginValidation ONLY_ACTIVE_ARCH=YES ARCHS=arm64 \
    MARKETING_VERSION=0.7.4 CURRENT_PROJECT_VERSION=99999 &&
  codesign --force --deep --sign - build/Build/Products/Release/herdrm.app &&
  codesign --verify --deep --strict build/Build/Products/Release/herdrm.app
} >> "$LOG" 2>&1
code=$?; echo "$code" > build/local-build.status
echo "Build finished with code $code (log: $LOG)"; grep -E 'error:' "$LOG" | sort -u | head -20
