# Lens: make | make test | make install | make release  (~/.dotfiles/CONVENTIONS.md)
#   make run   build, stop any running Lens, open the fresh bundle
EXEC     := Lens
CONFIG   := release
STAGE    := $(HOME)/Library/Caches/LensBuild
SCRATCH  := $(STAGE)/scratch
BUILD    := $(SCRATCH)/$(CONFIG)/$(EXEC)
BUNDLE   := $(STAGE)/Lens.app
CONTENTS := $(BUNDLE)/Contents
ZIP      := $(STAGE)/Lens.zip

## CommandLineTools-only Macs lack the SwiftUI macro plugin the default SDK needs: fall back to the newest
## installed SDK where @State is still a property wrapper (same workaround as murmur).
SWIFT_PLUGINS := $(shell xcrun -f swift | sed 's|/bin/swift$$|/lib/swift/host/plugins|')
SDK           := $(shell xcrun --show-sdk-path)
ifeq ($(wildcard $(SWIFT_PLUGINS)/libSwiftUIMacros.dylib),)
SDK := $(shell for sdk in $$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk 2>/dev/null); do \
         module="$$sdk/System/Library/Frameworks/SwiftUICore.framework/Versions/A/Modules/SwiftUICore.swiftmodule"; \
         if [ -d "$$module" ] && ! grep -rqs 'type: "StateMacro"' "$$module"; then echo "$$sdk"; fi; \
       done | sort -V | tail -1)
TESTFLAG := $(if $(wildcard $(SWIFT_PLUGINS)/testing/libTestingMacros.dylib), \
              -Xswiftc -plugin-path -Xswiftc "$(SWIFT_PLUGINS)/testing")
## newer CommandLineTools keep Testing.framework outside the SDK: find it and its interop dylib
CLT_DEV  := /Library/Developer/CommandLineTools/Library/Developer
TESTFLAG += $(if $(wildcard $(CLT_DEV)/Frameworks/Testing.framework), \
              -Xswiftc -F -Xswiftc $(CLT_DEV)/Frameworks -Xlinker -rpath -Xlinker $(CLT_DEV)/Frameworks \
              -Xlinker -rpath -Xlinker $(CLT_DEV)/usr/lib)
endif
SDKFLAG       := $(if $(SDK),--sdk "$(SDK)")

## A stable signature keeps the Accessibility/Screen Recording grants across rebuilds:
## Developer ID, else any codesigning identity (the shared self-signed cert), else ad-hoc.
SIGN_ID := $(shell security find-identity -v -p codesigning 2>/dev/null \
             | grep "Developer ID Application" | head -1 | sed -E 's/.*"(.*)".*/\1/')
ifeq ($(strip $(SIGN_ID)),)
SIGN_ID := $(shell security find-identity -v -p codesigning 2>/dev/null \
             | grep '"' | head -1 | sed -E 's/.*"(.*)".*/\1/')
endif
ifeq ($(strip $(SIGN_ID)),)
SIGN_ID := -
endif

## Harper (offline grammar, rust/lens-harper): a static lib that cargo rebuilds only when its sources change.
HARPER_TARGET := $(SCRATCH)/harper-target
HARPER_LINK   := -Xlinker -L"$(HARPER_TARGET)/release" -Xlinker -llens_harper

.PHONY: all build test app run zip install clean release harper

all: app

harper:
	cargo build --manifest-path rust/lens-harper/Cargo.toml --release --target-dir "$(HARPER_TARGET)"

build: harper
	swift build -c $(CONFIG) --scratch-path "$(SCRATCH)" $(SDKFLAG) $(HARPER_LINK)

test: harper
	swift test --scratch-path "$(SCRATCH)" $(SDKFLAG) $(TESTFLAG) $(HARPER_LINK)

app: build
	@rm -rf "$(BUNDLE)"
	@mkdir -p "$(CONTENTS)/MacOS" "$(CONTENTS)/Resources"
	@cp "$(BUILD)" "$(CONTENTS)/MacOS/$(EXEC)"
	@cp Resources/Info.plist "$(CONTENTS)/Info.plist"
	@v=1.0.$$(git rev-list --count HEAD 2>/dev/null || echo 0); sha=$$(git rev-parse --short HEAD 2>/dev/null || echo unknown); \
	  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $$v" -c "Set :CFBundleVersion $$v" -c "Add :LensGitCommit string $$sha" "$(CONTENTS)/Info.plist"
	@cp Resources/setup.sh "$(CONTENTS)/Resources/setup.sh"
	@printf 'APPL????' > "$(CONTENTS)/PkgInfo"
	@xattr -cr "$(BUNDLE)"
	@codesign --force --sign "$(SIGN_ID)" --options runtime --timestamp=none "$(BUNDLE)"
	@echo "built $(BUNDLE)  [signed: $(SIGN_ID)]"

run: app
	@pkill -f "/Lens.app/Contents/MacOS/Lens" 2>/dev/null || true
	@open "$(BUNDLE)"

zip: app
	@rm -f "$(ZIP)" && ditto -c -k --norsrc --keepParent "$(BUNDLE)" "$(ZIP)"

install: zip
	@$(HOME)/.dotfiles/setup.sh apps "$(ZIP)"

clean:
	@rm -rf .build "$(STAGE)"

# One rolling GitHub release (tag r<commits>-<sha>): create the new one, then delete every older one.
release:
	@git diff --quiet HEAD || { echo "release: commit your changes first"; exit 1; }
	@git push -q origin HEAD
	@$(MAKE) --no-print-directory zip
	@tag="r$$(git rev-list --count HEAD)-$$(git rev-parse --short HEAD)"; \
	  if gh release view "$$tag" >/dev/null 2>&1; then gh release upload "$$tag" "$(ZIP)" --clobber; else \
	  gh release create "$$tag" "$(ZIP)" --target "$$(git rev-parse HEAD)" --latest \
	    --title "Lens $$(git rev-parse --short HEAD)" \
	    --notes "Built $$(date '+%Y-%m-%d %H:%M %Z') from $$(git rev-parse HEAD). Install/update: ~/.dotfiles/setup.sh apps lens."; fi && \
	  for t in $$(gh release list --limit 100 --json tagName -q '.[].tagName'); do [ "$$t" = "$$tag" ] || gh release delete "$$t" -y --cleanup-tag; done
	@echo "released Lens $$(git rev-parse --short HEAD)"
