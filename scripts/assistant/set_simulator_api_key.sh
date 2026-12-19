#!/usr/bin/env bash
# Give Simulator runs of the assistant a Claude API key, without committing it.
#
# App Attest doesn't work in the Simulator, so Debug builds there read
# ANTHROPIC_API_KEY from the launch environment instead. This script:
#   1. stores the key in your login Keychain (so run_evals.sh can reuse it), and
#   2. writes a personal scheme, "ShiftScheduler (Claude key)", that launches
#      the app with ANTHROPIC_API_KEY set.
# The scheme lives in ShiftScheduler.xcodeproj/xcuserdata/, which git ignores.
# The shared ShiftScheduler scheme is never touched. Release builds ignore the
# key entirely.
#
# Create the key at https://platform.claude.com/settings/keys. A key that's
# only for this app, in a workspace with a spend limit, is the safest choice.
#
# Usage:
#   scripts/assistant/set_simulator_api_key.sh            # prompts for the key (hidden)
#   pbpaste | scripts/assistant/set_simulator_api_key.sh  # reads it from stdin
#   scripts/assistant/set_simulator_api_key.sh --remove   # deletes the scheme and Keychain item
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROJECT="$REPO/ShiftScheduler.xcodeproj"
SHARED_SCHEME="$PROJECT/xcshareddata/xcschemes/ShiftScheduler.xcscheme"
USER_SCHEMES="$PROJECT/xcuserdata/$(id -un).xcuserdatad/xcschemes"
USER_SCHEME="$USER_SCHEMES/ShiftScheduler (Claude key).xcscheme"
KEYCHAIN_SERVICE="ShiftScheduler.ANTHROPIC_API_KEY"

fail() { echo "error: $*" >&2; exit 1; }

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0
fi

if [[ "${1:-}" == "--remove" ]]; then
  rm -f "$USER_SCHEME" && echo "Removed the personal scheme."
  security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$(id -un)" >/dev/null 2>&1 \
    && echo "Removed the key from your Keychain." || echo "No key was in your Keychain."
  exit 0
fi

[[ -f "$SHARED_SCHEME" ]] || fail "$SHARED_SCHEME not found"
git -C "$REPO" check-ignore -q "$USER_SCHEME" \
  || fail "$USER_SCHEME is not git-ignored; refusing to write a key there"

if [[ -t 0 ]]; then
  read -r -s -p "Paste your Claude API key (input hidden): " KEY; echo
else
  read -r KEY || true
fi
KEY="$(printf '%s' "$KEY" | tr -d '[:space:]')"
[[ -n "$KEY" ]] || fail "no key given"
[[ "$KEY" == sk-ant-* ]] || fail "that doesn't look like a Claude API key (they start with sk-ant-)"

security add-generic-password -U -s "$KEYCHAIN_SERVICE" -a "$(id -un)" -w "$KEY" \
  -l "Claude API key for ShiftScheduler Simulator runs"
echo "Saved the key in your login Keychain ($KEYCHAIN_SERVICE)."

mkdir -p "$USER_SCHEMES"
# Copy the shared scheme and add the key to its Run action's environment.
KEY="$KEY" python3 -I - "$SHARED_SCHEME" "$USER_SCHEME" <<'PY'
import os, sys
from xml.sax.saxutils import quoteattr
src, dst = sys.argv[1], sys.argv[2]
text = open(src, encoding="utf-8").read()
if "<EnvironmentVariables>" in text:
    sys.exit("error: the shared scheme already has environment variables; edit it by hand")
block = (
    "      <EnvironmentVariables>\n"
    "         <EnvironmentVariable\n"
    '            key = "ANTHROPIC_API_KEY"\n'
    f"            value = {quoteattr(os.environ['KEY'])}\n"
    '            isEnabled = "YES">\n'
    "         </EnvironmentVariable>\n"
    "      </EnvironmentVariables>\n"
)
marker = "   </LaunchAction>"
if text.count(marker) != 1:
    sys.exit("error: couldn't find the scheme's Run action")
text = text.replace(marker, block + marker)
fd = os.open(dst, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w", encoding="utf-8") as f:
    f.write(text)
PY
echo "Wrote the personal scheme \"ShiftScheduler (Claude key)\"."
echo
echo "In Xcode, pick \"ShiftScheduler (Claude key)\" in the scheme menu, choose a"
echo "Simulator and press Run. The sparkles button should appear in the app."
