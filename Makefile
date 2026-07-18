SHELL := /bin/bash
.DEFAULT_GOAL := help

.PHONY: help generate build test check clean

help:
	@printf '%s\n' \
		'make generate Generate the Xcode project with XcodeGen' \
		'make build    Build the Relay Companion app and widget' \
		'make test     Run macOS unit tests' \
		'make check    Generate, build, and test' \
		'make clean    Remove generated build products'

generate:
	@xcodegen generate

build: generate
	@xcodebuild -project RelayCompanion.xcodeproj -scheme RelayCompanion -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData build

test: generate
	@xcodebuild -project RelayCompanion.xcodeproj -scheme RelayCompanion -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData test

check: build test

clean:
	@rm -rf DerivedData RelayCompanion.xcodeproj
