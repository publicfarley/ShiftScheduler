#!/usr/bin/env bash
# Set the Claude App Attest client ID the app ships with.
#
# Writes the CLAUDE_CLIENT_ID build setting for the app target (Debug and
# Release) in ShiftScheduler.xcodeproj. Info.plist reads it as ClaudeClientID,
# and the app uses it to sign in to Claude with App Attest on a device.
#
# The client ID is not a secret: it identifies the app integration and ships
# inside every build. It is fine to commit.
#
# Usage:
#   scripts/assistant/set_client_id.sh clid_0123456789abcdef
#   scripts/assistant/set_client_id.sh --show
#   scripts/assistant/set_client_id.sh --clear
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PBXPROJ="$REPO/ShiftScheduler.xcodeproj/project.pbxproj"

fail() { echo "error: $*" >&2; exit 1; }
usage() { sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; }

[[ -f "$PBXPROJ" ]] || fail "$PBXPROJ not found"

current() { grep -E '^[[:space:]]*CLAUDE_CLIENT_ID = ' "$PBXPROJ" | sed -E 's/.*= "?([^";]*)"?;.*/\1/' | sort -u; }

case "${1:-}" in
  ""|-h|--help) usage; exit 0 ;;
  --show)
    value="$(current)"
    if [[ -z "$value" ]]; then echo "CLAUDE_CLIENT_ID is empty (the assistant is off on devices)."
    else echo "CLAUDE_CLIENT_ID = $value"; fi
    exit 0 ;;
  --clear) NEW="" ;;
  clid_*)
    NEW="$1"
    [[ "$NEW" =~ ^clid_[A-Za-z0-9_-]+$ ]] || fail "'$NEW' doesn't look like a client ID (clid_ then letters, digits, _ or -)"
    ;;
  *) fail "expected a value starting with clid_ (copy it from the Claude Console), or --show / --clear" ;;
esac

count="$(grep -cE '^[[:space:]]*CLAUDE_CLIENT_ID = ' "$PBXPROJ" || true)"
[[ "$count" == "2" ]] || fail "expected CLAUDE_CLIENT_ID in 2 build configurations, found $count"

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
sed -E "s/^([[:space:]]*CLAUDE_CLIENT_ID = ).*;$/\1\"$NEW\";/" "$PBXPROJ" >"$tmp"
cat "$tmp" >"$PBXPROJ"

if [[ -z "$NEW" ]]; then echo "Cleared CLAUDE_CLIENT_ID."
else echo "Set CLAUDE_CLIENT_ID = $NEW (Debug and Release)."; fi
echo "Commit ShiftScheduler.xcodeproj/project.pbxproj to keep it."
