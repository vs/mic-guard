PREFIX   ?= $(HOME)/.local
APP_DIR  := $(PREFIX)/lib/mic-guard.app
BIN      := $(APP_DIR)/Contents/MacOS/mic-guard
LINK     := $(PREFIX)/bin/mic-guard
LABEL    := local.mic-guard
PLIST    := $(HOME)/Library/LaunchAgents/$(LABEL).plist
LOG      := $(HOME)/Library/Logs/mic-guard.log
# Name patterns of the headsets whose microphone mic-guard replaces, as one
# plist <string> per pattern.
DEVICES  ?= Bose
DOMAIN   := gui/$(shell id -u)
VERSION  := $(shell sed -n 's/^let version = "\(.*\)"$$/\1/p' mic-guard.swift)
MIN_OS   := 12.0
ARCHIVE  := mic-guard-$(VERSION)-macos-universal.tar.gz

.PHONY: build icon install uninstall restart status log clean release

build: build/mic-guard.app

# One binary for Apple silicon and Intel in an app bundle with an icon and a
# Get Info line that links the repository. Signed ad hoc.
build/mic-guard.app: mic-guard.swift Info.plist.in assets/AppIcon.icns
	@rm -rf $@ build/bin && mkdir -p $@/Contents/MacOS $@/Contents/Resources build/bin
	swiftc -O -target arm64-apple-macos$(MIN_OS) -o build/bin/mic-guard-arm64 mic-guard.swift
	swiftc -O -target x86_64-apple-macos$(MIN_OS) -o build/bin/mic-guard-x86_64 mic-guard.swift
	lipo -create -output $@/Contents/MacOS/mic-guard build/bin/mic-guard-arm64 build/bin/mic-guard-x86_64
	sed -e 's|@VERSION@|$(VERSION)|' -e 's|@MIN_OS@|$(MIN_OS)|' Info.plist.in > $@/Contents/Info.plist
	cp assets/AppIcon.icns $@/Contents/Resources/
	codesign --force --sign - $@
	codesign --verify --strict $@

# The icon from assets/artwork.png (full-bleed square art): the macOS tile
# shape and margins, then every size.
icon:
	@mkdir -p build/icon/AppIcon.iconset
	swiftc -O -o build/icon/squircle assets/squircle.swift
	build/icon/squircle assets/artwork.png assets/AppIcon.png
	for s in 16 32 128 256 512; do \
	  sips -z $$s $$s assets/AppIcon.png --out build/icon/AppIcon.iconset/icon_$${s}x$${s}.png >/dev/null; \
	  sips -z $$((s*2)) $$((s*2)) assets/AppIcon.png --out build/icon/AppIcon.iconset/icon_$${s}x$${s}@2x.png >/dev/null; \
	done
	iconutil -c icns build/icon/AppIcon.iconset -o assets/AppIcon.icns

# The app bundle, packed with the docs, plus a SHA-256 checksum.
release: dist/$(ARCHIVE)

dist/$(ARCHIVE): build README.md LICENSE CHANGELOG.md
	@rm -rf build/pkg dist && mkdir -p build/pkg dist
	cp -R build/mic-guard.app build/pkg/
	cp README.md LICENSE CHANGELOG.md build/pkg/
	COPYFILE_DISABLE=1 tar -czf $@ -C build/pkg mic-guard.app README.md LICENSE CHANGELOG.md
	cd dist && shasum -a 256 $(ARCHIVE) > $(ARCHIVE).sha256
	@echo "built dist/$(ARCHIVE)"

install: build
	@mkdir -p $(dir $(APP_DIR)) $(dir $(LINK)) $(dir $(PLIST))
	rm -rf $(APP_DIR) && cp -R build/mic-guard.app $(APP_DIR)
	ln -sf $(BIN) $(LINK)
	sed -e 's|@LABEL@|$(LABEL)|' -e 's|@BIN@|$(BIN)|' -e 's|@LOG@|$(LOG)|' \
	    -e 's|@DEVICES@|$(foreach d,$(DEVICES),<string>$(d)</string>)|' \
	    mic-guard.plist.in > $(PLIST)
	-launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null
	launchctl bootstrap $(DOMAIN) $(PLIST)
	@echo "mic-guard is running; log: $(LOG)"

uninstall:
	-launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null
	rm -rf $(PLIST) $(LINK) $(APP_DIR)

restart:
	launchctl kickstart -k $(DOMAIN)/$(LABEL)

status:
	@launchctl print $(DOMAIN)/$(LABEL) 2>/dev/null | grep -E '^\s+(state|pid|last exit code) =' || echo "not loaded"

log:
	@tail -n 20 $(LOG)

clean:
	rm -rf build dist
