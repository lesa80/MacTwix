APP := build/MacTwix.app
VENDOR := Vendor/MediaRemoteAdapter
ADAPTER := .build/media-remote
ICON := .build/AppIcon.iconset

.PHONY: build test run dmg adapter
build: adapter .build/AppIcon.icns
	swift build -c release
	bash Scripts/package.sh "$$(swift build -c release --show-bin-path)/MacTwix"

.PHONY: universal release check-install
universal: adapter .build/AppIcon.icns
	bash Scripts/universal.sh
	bash Scripts/package.sh .build/universal/MacTwix

release: test universal
	bash Scripts/dmg.sh
	bash Scripts/release.sh
	bash Tests/Installer.sh

check-install:
	bash Tests/Installer.sh

.PHONY: setup-signing
setup-signing:
	bash Scripts/setup-signing.sh

adapter:
	cmake -S $(VENDOR) -B $(ADAPTER) -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0
	cmake --build $(ADAPTER) --target MediaRemoteAdapter --parallel 6

.build/AppIcon.icns: Scripts/Icon.swift
	mkdir -p $(ICON)
	swift Scripts/Icon.swift $(ICON)
	iconutil -c icns -o $@ $(ICON)

test:
	@plugins="$$(xcode-select -p)/usr/lib/swift/host/plugins/testing"; \
	if [ -d "$$plugins" ]; then swift test -Xswiftc -plugin-path -Xswiftc "$$plugins"; \
	else swift test; fi

run: build
	open $(APP)

dmg: build
	bash Scripts/dmg.sh

.PHONY: smoke
smoke: build
	cmake --build $(ADAPTER) --target MediaRemoteAdapterTestClient
	python3 Scripts/SmokeTest.py
