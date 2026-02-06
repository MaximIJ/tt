APP_NAME    := TTBar
BUNDLE      := build/$(APP_NAME).app
CONTENTS    := $(BUNDLE)/Contents
MACOS_DIR   := $(CONTENTS)/MacOS
RES_DIR     := $(CONTENTS)/Resources
VERSION     := 2.0.0

PLIST       := com.m4x.ttbar.plist
PLISTDIR    := $(HOME)/Library/LaunchAgents

SWIFT_FLAGS := -O -framework AppKit -framework Security

.PHONY: build install uninstall run dmg test clean

build: $(MACOS_DIR)/ttbar $(MACOS_DIR)/tt $(CONTENTS)/Info.plist $(RES_DIR)

$(MACOS_DIR)/ttbar: TTBar.swift | $(MACOS_DIR)
	swiftc $(SWIFT_FLAGS) -o $@ $<
	codesign -s - $@

$(MACOS_DIR)/tt: tt | $(MACOS_DIR)
	cp tt $@
	chmod +x $@

$(CONTENTS)/Info.plist: Info.plist | $(CONTENTS)
	cp Info.plist $@

$(RES_DIR): | $(CONTENTS)
	mkdir -p $@
	@for f in icon.png icon_menu.png slack.png; do \
		[ -f $$f ] && cp $$f $@/ || true; \
	done

$(CONTENTS):
	mkdir -p $(CONTENTS)

$(MACOS_DIR): | $(CONTENTS)
	mkdir -p $(MACOS_DIR)

install: build
	@mkdir -p /Applications $(PLISTDIR)
	cp -R $(BUNDLE) /Applications/
	ln -sf /Applications/$(APP_NAME).app/Contents/MacOS/tt /usr/local/bin/tt
	cp $(PLIST) $(PLISTDIR)/$(PLIST)
	launchctl load $(PLISTDIR)/$(PLIST) 2>/dev/null || true
	@echo "Installed to /Applications/$(APP_NAME).app"
	@echo "CLI symlinked to /usr/local/bin/tt"

uninstall:
	launchctl unload $(PLISTDIR)/$(PLIST) 2>/dev/null || true
	rm -rf /Applications/$(APP_NAME).app
	rm -f /usr/local/bin/tt
	rm -f $(PLISTDIR)/$(PLIST)
	@echo "Uninstalled."

run: build
	@pkill -x ttbar 2>/dev/null || true
	@sleep 0.3
	open $(BUNDLE)
	@echo "$(APP_NAME) started."

dmg: build
	@rm -f build/$(APP_NAME)-$(VERSION).dmg
	hdiutil create -volname "$(APP_NAME)" \
		-srcfolder $(BUNDLE) \
		-ov -format UDZO \
		build/$(APP_NAME)-$(VERSION).dmg
	@echo "Created build/$(APP_NAME)-$(VERSION).dmg"

test:
	@bash test_tt.sh

clean:
	rm -rf build
	rm -f ttbar
