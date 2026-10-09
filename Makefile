.PHONY: project build build-app build-ios run demo seed unseed test ui-test lint format check

# The Xcode project is generated from project.yml (brew install xcodegen).
project:
	xcodegen generate

build:
	swift build -Xswiftc -warnings-as-errors

# Local builds sign with the team in project.yml, letting Xcode register this Mac and create the app's profile
# (with iCloud). CI has no signing certificate, so it builds unsigned (GitHub Actions sets CI).
SIGNING = $(if $(CI),CODE_SIGNING_ALLOWED=NO,-allowProvisioningUpdates -allowProvisioningDeviceRegistration)

build-app: project
	xcodebuild -project Cards.xcodeproj -scheme Cards \
		-destination 'platform=macOS' build $(SIGNING)

# Builds the app for iPhone and iPad (in the simulator, so it needs no signing), to catch iOS breakage early. Each
# time from a fresh build folder: Xcode has been seen to skip changed code in an incremental iOS build. The packages
# it downloads are kept.
build-ios: project
	rm -rf .build/ios
	xcodebuild -project Cards.xcodeproj -scheme Cards -destination 'generic/platform=iOS Simulator' build \
		-derivedDataPath .build/ios -clonedSourcePackagesDirPath .build/ios-packages CODE_SIGNING_ALLOWED=NO

APP = $$(xcodebuild -project Cards.xcodeproj -scheme Cards -destination 'platform=macOS' -showBuildSettings \
	| awk '/ BUILT_PRODUCTS_DIR/{print $$3}')/Cadence.app

# Builds the Mac app and opens it, without needing Xcode's Run button.
run: build-app
	open "$(APP)"

LIBRARY = $$HOME/Library/Containers/com.mdm.Cards/Data/Library/Application\ Support

# Quit Cards before these two, so only one copy has the library open.
define require_quit
	@if pgrep -x Cards >/dev/null; then echo "Quit Cards first."; exit 1; fi
endef

# Adds the sample decks to your real library, after copying the library to ~/Cards-library-backups.
seed: build-app
	$(require_quit)
	backup="$$HOME/Cards-library-backups/$$(date +%Y%m%d-%H%M%S)"; mkdir -p "$$backup" \
		&& cp $(LIBRARY)/default.store* "$$backup" && echo "Library backed up to $$backup"
	open "$(APP)" --args -SeedDemoData

# Removes the sample decks from your real library. Your own decks are not touched.
unseed: build-app
	$(require_quit)
	open "$(APP)" --args -RemoveDemoData

# Opens a separate copy filled with sample decks and study history. Nothing is saved, and your real library is untouched.
demo: build-app
	open -n "$(APP)" --args -DemoData

test:
	swift test

# End-to-end UI tests (macOS). Needs a logged-in desktop session, so it is not part of `check`.
# System log archives are not collected: each one is hundreds of megabytes.
ui-test: project
	xcodebuild -project Cards.xcodeproj -scheme Cards -destination 'platform=macOS' test \
		-collect-test-diagnostics never $(SIGNING)

lint:
	swiftlint --strict
	swift format lint --strict --recursive Sources Tests App UITests

format:
	swift format --in-place --recursive Sources Tests App UITests

# Everything CI runs. Requires Xcode, swiftlint and xcodegen.
check: build test lint build-app build-ios
