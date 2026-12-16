.PHONY: gen build run test kit-test uiux-test clean release install

CODE_SIGN_IDENTITY ?= -

gen:
	xcodegen generate

build: gen
	xcodebuild -project HerdrM.xcodeproj -scheme HerdrM -configuration Debug -derivedDataPath build build CODE_SIGN_IDENTITY="$(CODE_SIGN_IDENTITY)" CODE_SIGN_STYLE=Manual -skipPackagePluginValidation | tail -5

# Optimised build, ad-hoc signed, as Goat.app. Re-signed without the hardened runtime,
# whose library validation refuses the bundled Tailcat framework when the app has no
# Team ID. To install, copy it over /Applications/Goat.app with Goat closed.
release:
	./scripts/local-build.sh

install:
	./scripts/local-build.sh --install

# `open` only activates an already-running app, so a rebuilt binary would never
# be exercised. Quit the previous Debug instance first (the /Applications copy is untouched).
run: build
	pkill -f 'build/Build/Products/Debug/Goat.app/Contents/MacOS/Goat' || true
	sleep 1
	open build/Build/Products/Debug/Goat.app

# HerdrM UI/UX tests (HerdrMTests, hosted in the app): sidebar behavior through the real SidebarView.
UIUX_TEST = xcodebuild test \
	-project HerdrM.xcodeproj \
	-scheme HerdrM \
	-configuration Debug \
	-derivedDataPath build \
	-destination 'platform=macOS,arch=arm64' \
	CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual \
	-skipPackagePluginValidation

uiux-test: gen
	$(UIUX_TEST)

kit-test:
	cd Packages/HerdrKit && swift test

test: kit-test

clean:
	rm -rf build build.noindex HerdrM.xcodeproj Packages/HerdrKit/.build
