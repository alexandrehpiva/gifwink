.PHONY: test build lint format app install install-hooks brand release-app dmg zip release version-check check-text scan

VERSION := $(shell cat VERSION)
SWIFT := swift
SWIFT_FORMAT := $(shell xcrun --find swift-format 2>/dev/null || command -v swift-format)
BRAND := build/brand
APP_NAME := Gifwink
RELEASE_APP := build/release-app/$(APP_NAME).app
APP_DEST := $(HOME)/Applications/$(APP_NAME).app

test:
	$(SWIFT) test

build:
	$(SWIFT) build

lint:
	@test -n "$(SWIFT_FORMAT)" || { echo "swift-format is not installed" >&2; exit 1; }
	$(SWIFT_FORMAT) lint --recursive --strict Sources Tests Package.swift

format:
	$(SWIFT_FORMAT) format --recursive --in-place Sources Tests Package.swift

install-hooks:
	git config core.hooksPath .githooks

brand:
	bash bundle/render-brand.sh $(BRAND)

app: brand
	$(SWIFT) build -c release
	bash bundle/make-app-bundle.sh .build/release/$(APP_NAME) bundle/Info.plist build/$(APP_NAME).app $(BRAND)/AppIcon.icns

install: brand
	$(SWIFT) build -c release
	bash bundle/make-app-bundle.sh .build/release/$(APP_NAME) bundle/Info.plist "$(APP_DEST)" $(BRAND)/AppIcon.icns

# Universal release: each slice is built on its own and merged with lipo, so a
# full Xcode install is not required.
UNIVERSAL_BIN := build/universal/$(APP_NAME)

release-app: brand
	$(SWIFT) build -c release --arch arm64
	$(SWIFT) build -c release --arch x86_64
	mkdir -p build/universal
	lipo -create -output $(UNIVERSAL_BIN) \
		.build/arm64-apple-macosx/release/$(APP_NAME) \
		.build/x86_64-apple-macosx/release/$(APP_NAME)
	bash bundle/make-app-bundle.sh $(UNIVERSAL_BIN) bundle/Info.plist $(RELEASE_APP) $(BRAND)/AppIcon.icns

dmg: release-app
	bash bundle/make-dmg.sh $(RELEASE_APP) $(BRAND)/background.png dist/$(APP_NAME)-$(VERSION).dmg

zip: release-app
	mkdir -p dist
	ditto -c -k --keepParent $(RELEASE_APP) dist/$(APP_NAME)-$(VERSION).zip

release: version-check lint test dmg zip
	cd dist && shasum -a 256 $(APP_NAME)-$(VERSION).dmg $(APP_NAME)-$(VERSION).zip

version-check:
	test "$(VERSION)" = "$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' bundle/Info.plist)"
	test "$(VERSION)" = "$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' bundle/Info.plist)"

check-text:
	bash scripts/check-text.sh

scan:
	gitleaks dir --redact -v .
	gitleaks git --redact -v .
