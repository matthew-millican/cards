.PHONY: project build build-app test lint format check

# The Xcode project is generated from project.yml (brew install xcodegen).
project:
	xcodegen generate

build:
	swift build -Xswiftc -warnings-as-errors

build-app: project
	xcodebuild -project MasterOfCards.xcodeproj -scheme MasterOfCards \
		-destination 'platform=macOS' build

test:
	swift test

lint:
	swiftlint --strict
	swift format lint --strict --recursive Sources Tests App

format:
	swift format --in-place --recursive Sources Tests App

# Everything CI runs. Requires Xcode, swiftlint and xcodegen.
check: build test lint build-app
