#!/usr/bin/env bash
# Check that the app is set up to reach Claude with App Attest.
#
# Without an argument it checks the project: the client ID build setting, the
# Info.plist key, the App Attest entitlement and the local Simulator key.
# Given a built product, it also checks what actually shipped in it.
#
# Usage:
#   scripts/assistant/check_config.sh
#   scripts/assistant/check_config.sh build/testflight/ShiftScheduler-<n>.xcarchive
#   scripts/assistant/check_config.sh path/to/ShiftScheduler.app
#   scripts/assistant/check_config.sh path/to/ShiftScheduler.ipa
#
# Exits 1 if anything a TestFlight build needs is missing.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO"
PBXPROJ="ShiftScheduler.xcodeproj/project.pbxproj"
PLIST="ShiftScheduler-Info.plist"
ENTITLEMENTS="ShiftScheduler.entitlements"
KEYCHAIN_SERVICE="ShiftScheduler.ANTHROPIC_API_KEY"
USER_SCHEME="ShiftScheduler.xcodeproj/xcuserdata/$(id -un).xcuserdatad/xcschemes/ShiftScheduler (Claude key).xcscheme"

problems=0
ok()   { echo "  ok    $*"; }
bad()  { echo "  FAIL  $*"; problems=$((problems + 1)); }
note() { echo "  note  $*"; }

echo "Project"
ids="$(grep -E '^[[:space:]]*CLAUDE_CLIENT_ID = ' "$PBXPROJ" | sed -E 's/.*= "?([^";]*)"?;.*/\1/' | sort -u)"
if [[ "$ids" =~ ^clid_[A-Za-z0-9_-]+$ ]]; then ok "CLAUDE_CLIENT_ID = $ids"
else bad "CLAUDE_CLIENT_ID is not set (run scripts/assistant/set_client_id.sh clid_...)"; fi

if /usr/libexec/PlistBuddy -c 'Print :ClaudeClientID' "$PLIST" 2>/dev/null | grep -q 'CLAUDE_CLIENT_ID'; then
  ok "$PLIST maps ClaudeClientID to the build setting"
else bad "$PLIST has no ClaudeClientID = \$(CLAUDE_CLIENT_ID)"; fi

env="$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.devicecheck.appattest-environment' "$ENTITLEMENTS" 2>/dev/null)"
if [[ "$env" == "production" ]]; then ok "App Attest entitlement (production)"
else bad "App Attest entitlement missing or not production in $ENTITLEMENTS"; fi

echo
echo "This Mac (Simulator only; not needed for TestFlight)"
if security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$(id -un)" >/dev/null 2>&1; then
  ok "API key saved in Keychain"
else note "no API key in Keychain (scripts/assistant/set_simulator_api_key.sh)"; fi
if [[ -f "$USER_SCHEME" ]]; then ok "personal scheme \"ShiftScheduler (Claude key)\" exists"
else note "no personal scheme with the key (scripts/assistant/set_simulator_api_key.sh)"; fi

if [[ $# -ge 1 ]]; then
  product="$1"
  echo
  echo "Built product: $product"
  tmp=""
  case "$product" in
    *.ipa)
      tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
      unzip -q "$product" -d "$tmp" || { bad "couldn't unzip $product"; exit 1; }
      app="$(find "$tmp/Payload" -maxdepth 1 -name '*.app' -print -quit)" ;;
    *.xcarchive) app="$(find "$product/Products/Applications" -maxdepth 1 -name '*.app' -print -quit)" ;;
    *.app) app="$product" ;;
    *) bad "expected a .app, .ipa or .xcarchive"; exit 1 ;;
  esac
  if [[ -z "${app:-}" || ! -d "$app" ]]; then bad "no .app found in $product"; exit 1; fi

  shipped="$(/usr/libexec/PlistBuddy -c 'Print :ClaudeClientID' "$app/Info.plist" 2>/dev/null)"
  if [[ "$shipped" =~ ^clid_ ]]; then ok "Info.plist ClaudeClientID = $shipped"
  else bad "Info.plist ClaudeClientID is '${shipped}' (the assistant will be off)"; fi

  signed="$(codesign -d --entitlements - --xml "$app" 2>/dev/null)"
  if grep -q 'appattest-environment' <<<"$signed"; then
    ok "signed with the App Attest entitlement"
  else bad "the signature has no App Attest entitlement (check the App ID's capabilities)"; fi
fi

echo
if [[ "$problems" -eq 0 ]]; then echo "All required checks passed."
else echo "$problems required check(s) failed."; fi
[[ "$problems" -eq 0 ]]
