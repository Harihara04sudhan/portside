# Builds with Xcode 16 or later, or with the Command Line Tools for Xcode 16 or later.
# The ones for Xcode 27 need their macOS 26 SDK: see the README. The tests run with all of
# these except the Command Line Tools for Xcode 26: see CONTRIBUTING.md.
# No dependencies.

APP     := Portside
OUT     := build.noindex
BUNDLE  := $(OUT)/$(APP).app
INSTALL := $(HOME)/Applications/$(APP).app
BIN     := $(HOME)/.local/bin

.PHONY: build test release app run install uninstall icon snapshot clean

build:
	swift build

test:
	swift test

release:
	swift build -c release

app: release
	rm -rf $(BUNDLE)
	mkdir -p $(BUNDLE)/Contents/MacOS $(BUNDLE)/Contents/Resources
	cp .build/release/PortsideApp $(BUNDLE)/Contents/MacOS/$(APP)
	cp Support/Info.plist $(BUNDLE)/Contents/Info.plist
	cp Support/AppIcon.icns $(BUNDLE)/Contents/Resources/AppIcon.icns
	codesign --force --sign - $(BUNDLE)
	@echo "built $(BUNDLE)"

run: app
	open $(BUNDLE)

# Copies the app to ~/Applications and the CLI to ~/.local/bin.
install: app
	pkill -x $(APP) || true
	rm -rf $(INSTALL)
	mkdir -p $(HOME)/Applications $(BIN)
	cp -R $(BUNDLE) $(INSTALL)
	cp .build/release/portside $(BIN)/portside
	open $(INSTALL)
	@echo "installed $(INSTALL) and $(BIN)/portside"

uninstall:
	pkill -x $(APP) || true
	rm -rf $(INSTALL) $(BIN)/portside

icon:
	swift Support/make-icon.swift $(OUT)/AppIcon.iconset
	iconutil -c icns $(OUT)/AppIcon.iconset -o Support/AppIcon.icns

# README screenshots, drawn from made-up sample data.
snapshot: build
	.build/debug/PortsideApp --snapshot docs/panel-dark.png
	.build/debug/PortsideApp --snapshot docs/panel-light.png --light

clean:
	rm -rf .build $(OUT)
