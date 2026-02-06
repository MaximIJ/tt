# TTBar

A macOS menu bar app and CLI for sending notifications via Telegram or Slack.

## Installation

### From DMG

1. Download the latest `.dmg` from releases
2. Drag `TTBar.app` to `/Applications`
3. Run `TTBar.app` — a menu bar icon appears
4. Install the CLI: `/Applications/TTBar.app/Contents/MacOS/tt install-cli`

### From source

```bash
git clone https://github.com/m4x/ttbar.git
cd ttbar
make build        # builds build/TTBar.app
make install      # copies to /Applications, symlinks CLI, loads LaunchAgent
```

## Setup

### GUI (recommended)

Click the menu bar icon → **Settings...** to configure credentials. Values are stored in your macOS Keychain.

### CLI

```bash
tt setup
```

Interactive wizard that prompts for each credential and stores them in Keychain.

### Environment variables (legacy)

You can still use environment variables. Keychain values take priority.

```bash
export TELEGRAM_BOT_TOKEN="your-bot-token"
export TELEGRAM_CHAT_ID="your-chat-id"
export SLACK_WEBHOOK_URL="https://hooks.slack.com/services/..."
```

## CLI Usage

```
tt notify "Hello world"       # Send via active channel
tt channel                    # Show active channel
tt channel slack              # Switch to Slack
tt channel telegram           # Switch to Telegram
tt setup                      # Configure credentials via Keychain
tt install-cli                # Symlink CLI from .app bundle to /usr/local/bin
tt --version                  # Show version
tt --help                     # Show help
```

## Migrating from env vars

If you previously used environment variables:

1. Run `tt setup` to store credentials in Keychain
2. Remove the env vars from your shell profile
3. Everything continues to work — Keychain is checked first, env vars are the fallback

## Building

```bash
make build      # Build TTBar.app in build/
make run        # Build and launch
make test       # Run CLI tests
make dmg        # Create distributable DMG
make install    # Install to /Applications
make uninstall  # Remove from /Applications
make clean      # Remove build artifacts
```

### Requirements

- macOS 13.0+
- Xcode Command Line Tools (`xcode-select --install`)
- `jq` (for Slack JSON encoding; ships with macOS 14+, or `brew install jq`)

## Architecture

- **TTBar.app** — menu bar app (`TTBar.swift`) with channel picker and Settings UI
- **tt** — bash CLI bundled inside the `.app` at `Contents/MacOS/tt`
- Credentials stored in macOS Keychain under service `com.m4x.ttbar`
- Active channel stored in `~/.config/tt/channel`
- LaunchAgent auto-starts the app at login

## License

MIT
