.PHONY: gen build run test kit-test clean install

CODE_SIGN_IDENTITY ?= -

gen:
	xcodegen generate

build: gen
	xcodebuild -project HerdrM.xcodeproj -scheme HerdrM -configuration Debug -derivedDataPath build build CODE_SIGN_IDENTITY="$(CODE_SIGN_IDENTITY)" CODE_SIGN_STYLE=Manual -skipPackagePluginValidation | tail -5

# Optimised build, ad-hoc signed, copied to /Applications/Goat.app (quit Goat first).
install:
	./scripts/local-build.sh --install

# `open` only activates an already-running app, so a rebuilt binary would never
# be exercised. Quit the previous Debug instance first (the /Applications copy is untouched).
run: build
	pkill -f 'build/Build/Products/Debug/Goat.app/Contents/MacOS/Goat' || true
	sleep 1
	open build/Build/Products/Debug/Goat.app

kit-test:
	cd Packages/HerdrKit && swift test

test: kit-test

clean:
	rm -rf build build.noindex HerdrM.xcodeproj Packages/HerdrKit/.build
