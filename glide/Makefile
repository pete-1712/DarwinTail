ACTIVE_DEV_DIR := $(shell xcode-select -p 2>/dev/null)
SWIFT := $(shell command -v swift 2>/dev/null)
ifeq ($(SWIFT),)
SWIFT := /Library/Developer/CommandLineTools/usr/bin/swift
endif

ifeq ($(ACTIVE_DEV_DIR),/Library/Developer/CommandLineTools)
CLT_CXX := /Library/Developer/CommandLineTools/SDKs/MacOSX.sdk/usr/include/c++/v1
ifneq ($(wildcard $(CLT_CXX)),)
SWIFT_FLAGS := -Xcxx -isystem -Xcxx $(CLT_CXX)
endif
endif

.PHONY: build release test app install doctor demo bench clean

build:
	$(SWIFT) build $(SWIFT_FLAGS)

release:
	$(SWIFT) build -c release $(SWIFT_FLAGS)

test:
	$(SWIFT) run $(SWIFT_FLAGS) GlideSelfTest

app:
	./scripts/build-app.sh

install: app
	mkdir -p ~/Applications ~/.local/bin
	rm -rf ~/Applications/Glide.app
	cp -R dist/Glide.app ~/Applications/Glide.app
	ln -sf ~/Applications/Glide.app/Contents/Resources/bin/glide ~/.local/bin/glide
	@echo "Installed ~/Applications/Glide.app and ~/.local/bin/glide"

doctor:
	$(SWIFT) run glide doctor

demo:
	$(SWIFT) run glide demo

bench:
	$(SWIFT) run glide bench

clean:
	rm -rf .build dist
