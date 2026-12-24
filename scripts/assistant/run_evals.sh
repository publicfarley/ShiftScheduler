#!/usr/bin/env bash
# Run the assistant evaluation suite against Claude Haiku 5.5 and report scores.
#
# Each run sends the suite's 52 prompts to Claude and is billed to the key's
# Console organization: roughly 10 cents a run (an estimate; check the
# Console's usage page after the first one).
#
# The key comes from ANTHROPIC_API_KEY if set, otherwise from the Keychain item
# that set_simulator_api_key.sh saves.
#
# Usage:
#   scripts/assistant/run_evals.sh                # one run
#   scripts/assistant/run_evals.sh --runs 3       # three runs, then suggested bars
#   scripts/assistant/run_evals.sh --runs 3 --apply   # ...and write those bars into the test
#   scripts/assistant/run_evals.sh --yes          # skip the cost confirmation
#
# Options:
#   --runs N         Number of runs (default 1).
#   --apply          Set the test's pass bars just under the worst score seen.
#   --yes            Don't ask before spending money.
#   --destination D  xcodebuild destination
#                    (default: platform=iOS Simulator,name=iPhone 18 Pro,OS=latest).
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO"
EVAL_FILE="ShiftSchedulerTests/Assistant/AssistantEvaluations.swift"
KEYCHAIN_SERVICE="ShiftScheduler.ANTHROPIC_API_KEY"
DEST='platform=iOS Simulator,name=iPhone 18 Pro,OS=latest'
RUNS=1
APPLY=0
YES=0

fail() { echo "error: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --runs) RUNS="${2:?--runs needs a number}"; shift ;;
    --apply) APPLY=1 ;;
    --yes) YES=1 ;;
    --destination) DEST="${2:?--destination needs a value}"; shift ;;
    -h|--help) sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) fail "unknown option $1" ;;
  esac
  shift
done
[[ "$RUNS" =~ ^[1-9][0-9]*$ ]] || fail "--runs must be a positive number"

KEY="${ANTHROPIC_API_KEY:-}"
if [[ -z "$KEY" ]]; then
  KEY="$(security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$(id -un)" -w 2>/dev/null || true)"
fi
[[ -n "$KEY" ]] || fail "no API key: set ANTHROPIC_API_KEY or run scripts/assistant/set_simulator_api_key.sh"

if [[ "$YES" -ne 1 ]]; then
  echo "This makes $RUNS billed evaluation run(s) against Claude Haiku 5.5 (about 10 cents each)."
  read -r -p "Continue? [y/N] " answer
  [[ "$answer" == [yY] ]] || { echo "Cancelled."; exit 0; }
fi

OUT="$REPO/build/assistant-evals"
mkdir -p "$OUT"
SCORES="$OUT/scores-$(date +%Y%m%d-%H%M%S).jsonl"
: >"$SCORES"

for ((run = 1; run <= RUNS; run++)); do
  echo
  echo "==> Run $run of $RUNS"
  LOG="$OUT/run-$run.log"
  before="$(wc -l <"$SCORES" | tr -d ' ')"
  # xcodebuild hands TEST_RUNNER_-prefixed variables to the test process
  # without the prefix. The key isn't written to any file or log.
  set +e
  TEST_RUNNER_RUN_ASSISTANT_EVALS=1 \
  TEST_RUNNER_ANTHROPIC_API_KEY="$KEY" \
  TEST_RUNNER_ASSISTANT_EVAL_SCORES_FILE="$SCORES" \
  xcodebuild -project ShiftScheduler.xcodeproj -scheme ShiftScheduler \
    -destination "$DEST" \
    -only-testing:ShiftSchedulerTests/AssistantEvaluationTests \
    test >"$LOG" 2>&1
  status=$?
  set -e
  after="$(wc -l <"$SCORES" | tr -d ' ')"
  if [[ "$after" -le "$before" ]]; then
    if grep -q "Unable to find a device matching" "$LOG"; then
      echo "No simulator matches: $DEST" >&2
      echo "Available iPhone simulators:" >&2
      xcrun simctl list devices available | grep -E "^-- iOS|iPhone" >&2
      fail "pass --destination 'platform=iOS Simulator,name=<one above>,OS=<its version>' (nothing was billed)"
    fi
    tail -30 "$LOG" >&2
    fail "run $run produced no scores (full log: $LOG)"
  fi
  tail -1 "$SCORES"
  [[ "$status" -eq 0 ]] || echo "    (below the current bars; the misses are in $LOG)"
done

echo
python3 -I - "$SCORES" "$EVAL_FILE" "$APPLY" <<'PY'
import json, math, re, sys
scores_path, eval_file, apply = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
runs = [json.loads(l) for l in open(scores_path) if l.strip()]
names = ["percentPass", "allPass", "datesCorrect", "replyCorrect"]
print(f"{'metric':<14}" + "".join(f"run {i+1:<5}" for i in range(len(runs))) + "worst   suggested bar")
bars = {}
for n in names:
    vals = [r[n] for r in runs]
    worst = min(vals)
    # Just under the worst run, rounded down to a multiple of 0.05.
    bar = max(0.0, math.floor((worst - 0.01) * 20) / 20)
    bars[n] = bar
    print(f"{n:<14}" + "".join(f"{v:<9.3f}" for v in vals) + f"{worst:<8.3f}{bar:.2f}")
if not apply:
    print("\nRe-run with --apply to write these bars into the test.")
    sys.exit(0)
if len(runs) < 3:
    print("\nNot applying: use at least --runs 3 so one lucky run doesn't set the bar.")
    sys.exit(0)
text = open(eval_file, encoding="utf-8").read()
for n in names:
    pattern = rf"(#expect\({n} >= )[0-9.]+"
    text, count = re.subn(pattern, lambda m: m.group(1) + f"{bars[n]:.2f}", text)
    if count != 1:
        sys.exit(f"error: couldn't find the bar for {n} in {eval_file}")
text = re.sub(
    r"// Bars set on [0-9-]+ just under the worst of three on-device runs, to catch\n(\s*)// regressions\. Re-baseline them from three Claude Haiku 5\.5 runs\n\s*// \(scripts/assistant/run_evals\.sh --runs 3 --apply\)\.",
    lambda m: f"// Bars set just under the worst of {len(runs)} Claude Haiku 5.5 runs, to catch\n{m.group(1)}// regressions. Re-baseline with scripts/assistant/run_evals.sh --runs 3 --apply.",
    text,
)
open(eval_file, "w", encoding="utf-8").write(text)
print(f"\nWrote the new bars into {eval_file}. Review and commit it.")
PY
echo "Scores saved in $SCORES"
