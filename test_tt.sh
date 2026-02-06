#!/usr/bin/env bash
#
# Tests for the tt CLI. Exercises channel switching, validation,
# config file permissions, help/version flags, and edge cases.
# Does NOT test actual message sending (requires live credentials).
#

set -e

# Ensure tests use the local tt script, not any system-installed version
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
export PATH="$SCRIPT_DIR:$PATH"

PASS=0
FAIL=0
CHANNEL_FILE="$HOME/.config/tt/channel"

# ── Helpers ──────────────────────────────────────────────────────────

pass() { PASS=$((PASS + 1)); printf "  \033[32mPASS\033[0m %s\n" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf "  \033[31mFAIL\033[0m %s\n" "$1"; }

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    pass "$label"
  else
    fail "$label (expected '$expected', got '$actual')"
  fi
}

assert_contains() {
  local label="$1" needle="$2" haystack="$3"
  if echo "$haystack" | grep -q "$needle"; then
    pass "$label"
  else
    fail "$label (expected to contain '$needle')"
  fi
}

assert_exit() {
  local label="$1" expected_code="$2"
  shift 2
  local actual_code=0
  "$@" > /dev/null 2>&1 || actual_code=$?
  assert_eq "$label" "$expected_code" "$actual_code"
}

# Save original channel so we can restore it
ORIGINAL_CHANNEL=""
if [ -f "$CHANNEL_FILE" ]; then
  ORIGINAL_CHANNEL=$(cat "$CHANNEL_FILE")
fi

cleanup() {
  if [ -n "$ORIGINAL_CHANNEL" ]; then
    printf '%s\n' "$ORIGINAL_CHANNEL" > "$CHANNEL_FILE"
  fi
}
trap cleanup EXIT

# ── Tests ────────────────────────────────────────────────────────────

echo ""
echo "=== tt CLI tests ==="
echo ""

# 1. Version flag
echo "--- Flags ---"
out=$(tt --version)
assert_contains "--version shows version" "tt " "$out"

out=$(tt -v)
assert_contains "-v shows version" "tt " "$out"

# 2. Help flag
out=$(tt --help)
assert_contains "--help shows usage" "Usage:" "$out"
assert_contains "--help lists channels" "telegram" "$out"
assert_contains "--help lists setup command" "setup" "$out"
assert_contains "--help lists install-cli command" "install-cli" "$out"

out=$(tt -h)
assert_contains "-h shows usage" "Usage:" "$out"

# 3. No args shows help (exit 0)
out=$(tt)
assert_contains "no args shows help" "Usage:" "$out"

# 4. Channel get — default
echo ""
echo "--- Channel get/set ---"
echo "telegram" > "$CHANNEL_FILE"
out=$(tt channel)
assert_eq "channel reads telegram" "telegram" "$out"

# 5. Channel set — valid
out=$(tt channel slack)
assert_contains "set slack prints confirmation" "Channel set to slack" "$out"
out=$(tt channel)
assert_eq "channel reads slack after set" "slack" "$out"

# 6. Channel set — switch back
out=$(tt channel telegram)
assert_contains "set telegram prints confirmation" "Channel set to telegram" "$out"
out=$(tt channel)
assert_eq "channel reads telegram after set" "telegram" "$out"

# 7. Channel set — invalid
echo ""
echo "--- Validation ---"
out=$(tt channel garbage 2>&1 || true)
assert_contains "invalid channel rejected" "unknown channel" "$out"
# Verify the file was NOT changed
out=$(tt channel)
assert_eq "channel unchanged after invalid set" "telegram" "$out"

# 8. Corrupted config file falls back to telegram
echo "CORRUPTED_JUNK" > "$CHANNEL_FILE"
out=$(tt channel)
assert_eq "corrupted config falls back to telegram" "telegram" "$out"

# 9. Empty config file falls back to telegram
echo "" > "$CHANNEL_FILE"
out=$(tt channel)
assert_eq "empty config falls back to telegram" "telegram" "$out"

# 10. Config file permissions
echo "telegram" > "$CHANNEL_FILE"
tt channel slack > /dev/null
perms=$(stat -f "%Lp" "$CHANNEL_FILE")
assert_eq "channel file is mode 600" "600" "$perms"

# 11. Unknown command
echo ""
echo "--- Error handling ---"
assert_exit "unknown command exits 1" 1 tt foobar

# 12. notify without message
assert_exit "notify without message exits 1" 1 tt notify

# 13. notify with missing credentials (telegram)
echo ""
echo "--- Notify preconditions ---"
tt channel telegram > /dev/null
out=$(TELEGRAM_BOT_TOKEN="" TELEGRAM_CHAT_ID="" tt notify "test" 2>&1 || true)
assert_contains "telegram notify requires credentials" "TELEGRAM_BOT_TOKEN" "$out"
assert_contains "telegram error mentions Keychain or env" "Keychain or env" "$out"

# 14. notify with missing credentials (slack)
tt channel slack > /dev/null
out=$(SLACK_WEBHOOK_URL="" tt notify "test" 2>&1 || true)
assert_contains "slack notify requires SLACK_WEBHOOK_URL" "SLACK_WEBHOOK_URL" "$out"
assert_contains "slack error mentions Keychain or env" "Keychain or env" "$out"

# 15. install-cli outside .app bundle
echo ""
echo "--- install-cli ---"
out=$(tt install-cli 2>&1 || true)
assert_contains "install-cli rejects non-bundle" "must be run from inside TTBar.app" "$out"
assert_exit "install-cli outside .app exits 1" 1 tt install-cli

# ── Summary ──────────────────────────────────────────────────────────

echo ""
echo "==========================="
printf "Results: \033[32m%d passed\033[0m, \033[31m%d failed\033[0m\n" "$PASS" "$FAIL"
echo "==========================="
echo ""

[ "$FAIL" -eq 0 ] || exit 1
