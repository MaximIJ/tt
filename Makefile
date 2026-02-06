PREFIX   := /usr/local/bin
PLIST    := com.m4x.ttbar.plist
PLISTDIR := $(HOME)/Library/LaunchAgents
CONFDIR  := $(HOME)/.config/tt

.PHONY: build install uninstall run clean test

build: ttbar

ttbar: TTBar.swift
	swiftc -O -o ttbar TTBar.swift -framework AppKit
	codesign -s - ttbar

install: build
	@mkdir -p $(PREFIX) $(PLISTDIR) $(CONFDIR)
	cp ttbar $(PREFIX)/ttbar
	cp $(PLIST) $(PLISTDIR)/$(PLIST)
	@test -f $(CONFDIR)/channel || echo "telegram" > $(CONFDIR)/channel
	@chmod 600 $(CONFDIR)/channel
	@test -f $(CONFDIR)/icon.png || cp icon.png $(CONFDIR)/icon.png 2>/dev/null || true
	launchctl load $(PLISTDIR)/$(PLIST) 2>/dev/null || true
	@echo "Installed. TTBar will start at next login (or run 'make run' now)."

uninstall:
	launchctl unload $(PLISTDIR)/$(PLIST) 2>/dev/null || true
	rm -f $(PREFIX)/ttbar
	rm -f $(PLISTDIR)/$(PLIST)
	@echo "Uninstalled."

run: build
	@pkill -x ttbar 2>/dev/null || true
	@sleep 0.3
	./ttbar &
	@echo "ttbar started."

test:
	@bash test_tt.sh

clean:
	rm -f ttbar
