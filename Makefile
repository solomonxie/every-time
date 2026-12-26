# STORE=us|cn (default us = Canada/US) → Info.plist AppStoreRegion.
# DEVICE_UDID, TEAM_ID from env or a gitignored .env (see .env.example); APP_ID from Local.xcconfig.
-include .env
STORE   ?= us
SCHEME  := EveryTime
DERIVED := /tmp/everytime-build
APP     := EveryTime.app
APP_ID  := $(shell sed -n 's/^APP_BUNDLE_ID *= *//p' Local.xcconfig)
SIM     ?= iPhone 18 Pro

.PHONY: project device sim build preflight release screenshots

project:
	xcodegen generate

# Replaces the app on the phone, TestFlight build included, so it needs PHONE=1.
device:
	@test "$(PHONE)" = 1 || { echo "This replaces the app on the phone. Run: make device PHONE=1"; exit 1; }
	@$(MAKE) project
	@test -n "$(DEVICE_UDID)" || { echo "Set DEVICE_UDID (xcrun devicectl list devices)"; exit 1; }
	@test -n "$(TEAM_ID)" || { echo "Set TEAM_ID"; exit 1; }
	xcodebuild -scheme $(SCHEME) -destination id=$(DEVICE_UDID) -derivedDataPath $(DERIVED) \
		-allowProvisioningUpdates DEVELOPMENT_TEAM=$(TEAM_ID) STORE=$(STORE) build
	xcrun devicectl device install app --device $(DEVICE_UDID) $(DERIVED)/Build/Products/Debug-iphoneos/$(APP)

sim: project
	xcodebuild -scheme $(SCHEME) -destination 'generic/platform=iOS Simulator' -derivedDataPath $(DERIVED) \
		STORE=$(STORE) build
	xcrun simctl boot "$(SIM)" 2>/dev/null || true
	open -a Simulator
	xcrun simctl install "$(SIM)" $(DERIVED)/Build/Products/Debug-iphonesimulator/$(APP)
	xcrun simctl launch "$(SIM)" $(APP_ID)

# Compile check for a generic iPhone (app + widget); no install.
build: project
	xcodebuild -scheme $(SCHEME) -destination 'generic/platform=iOS' -derivedDataPath $(DERIVED) \
		-allowProvisioningUpdates -quiet build

# Clean tree, no placeholder signing values, privacy manifests, tests on DEVICE_UDID only with PHONE=1. FORCE=1 allows a dirty tree.
preflight:
	@DEVICE_UDID="$(DEVICE_UDID)" TEAM_ID="$(TEAM_ID)" FORCE="$(FORCE)" PHONE="$(PHONE)" scripts/preflight.sh

# Archive, sign for the App Store and upload — no Xcode Organizer. Runs preflight first.
# Needs Local.xcconfig (Team ID) and the app record in App Store Connect. BUILD= pins the build number.
release:
	@DEVICE_UDID="$(DEVICE_UDID)" TEAM_ID="$(TEAM_ID)" FORCE="$(FORCE)" PHONE="$(PHONE)" scripts/release-ios.sh $(BUILD)

# Resize iPhone shots to the App Store slots: make screenshots SHOTS=<dir>
screenshots:
	scripts/store-screenshots.sh $(SHOTS)
