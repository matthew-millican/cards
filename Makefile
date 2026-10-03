.PHONY: project build build-app run demo test ui-test lint format check

# The Xcode project is generated from project.yml (brew install xcodegen).
project:
	xcodegen generate

build:
	swift build -Xswiftc -warnings-as-errors

build-app: project
	xcodebuild -project Cards.xcodeproj -scheme Cards \
		-destination 'platform=macOS' build

APP = $$(xcodebuild -project Cards.xcodeproj -scheme Cards -destination 'platform=macOS' -showBuildSettings \
	| awk '/ BUILT_PRODUCTS_DIR/{print $$3}')/Cards.app

# Builds the Mac app and opens it, without needing Xcode's Run button.
run: build-app
	open "$(APP)"

# Opens a separate copy filled with sample decks and study history. Nothing is saved, and your real library is untouched.
demo: build-app
	open -n "$(APP)" --args -DemoData

test:
	swift test

# End-to-end UI tests (macOS). Needs a logged-in desktop session, so it is not part of `check`.
ui-test: project
	xcodebuild -project Cards.xcodeproj -scheme Cards -destination 'platform=macOS' test

lint:
	swiftlint --strict
	swift format lint --strict --recursive Sources Tests App UITests

format:
	swift format --in-place --recursive Sources Tests App UITests

# Everything CI runs. Requires Xcode, swiftlint and xcodegen.
check: build test lint build-app
