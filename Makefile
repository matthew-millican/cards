.PHONY: build test lint format check

build:
	swift build -Xswiftc -warnings-as-errors

test:
	swift test

lint:
	swiftlint --strict
	swift format lint --strict --recursive Sources Tests

format:
	swift format --in-place --recursive Sources Tests

# Everything CI runs. Requires Xcode (Swift Testing) and swiftlint (brew install swiftlint).
check: build test lint
