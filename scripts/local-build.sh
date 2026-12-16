#!/bin/bash
# Local Release build, ad-hoc signed. Never touches /Applications. The folder ends in
# .noindex so Spotlight never offers this copy instead of the installed app.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build.noindex; LOG=build.noindex/local-build.log; : > "$LOG"; rm -f build.noindex/local-build.status
{
  xcrun metal --version >/dev/null 2>&1 || xcodebuild -downloadComponent MetalToolchain
  build-tools/bin/xcodegen generate &&
  xcodebuild -project HerdrM.xcodeproj -scheme HerdrM -configuration Release -derivedDataPath build.noindex build \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual -skipPackagePluginValidation ONLY_ACTIVE_ARCH=YES ARCHS=arm64 \
    CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" &&
  codesign --force --deep --sign - build.noindex/Build/Products/Release/Goat.app &&
  codesign --verify --deep --strict build.noindex/Build/Products/Release/Goat.app
} >> "$LOG" 2>&1
code=$?; echo "$code" > build.noindex/local-build.status
echo "Build finished with code $code (log: $LOG)"; grep -E 'error:' "$LOG" | sort -u | head -20
