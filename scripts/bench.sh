#!/bin/bash
# Times the way from letting go of the keys to the first spoken word. Offline and silent: the microphone, the
# recognizer, the screen, Claude and the loudspeaker are stand-ins, and everything between them is Wisp's own code.
#
#   scripts/bench.sh launch plan|apiKey [SAMPLES]   the first question after a launch, one new process each
#   scripts/bench.sh later  plan|apiKey [SAMPLES]   later questions in one process
#
# Set these to change the scene. Times are in milliseconds.
#   WISP_BENCH_PAUSE   silence between the last word and letting go (500); negative: still talking
#   WISP_BENCH_HOLD    how long the keys are down (900)
#   WISP_BENCH_FINAL   what the recognizer takes for its final text once the sound has ended (300)
#   WISP_BENCH_RTT, WISP_BENCH_UPLINK   a network for the API key: round trip, megabits per second up (off)
#   WISP_BENCH_SCREENS, WISP_BENCH_LOOKUP, WISP_BENCH_CAPTURE   displays (1), finding them (40), each picture (40)

set -euo pipefail

readonly ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly BUILD=(--scratch-path "$ROOT/.build/bench" -c release -Xswiftc -enable-testing)

fail() { printf 'bench.sh: %s\n' "$*" >&2; exit 1; }

run_test() {
  local log="$1.log"
  WISP_BENCH_OUT="$1" WISP_BENCH_SAMPLES="$2" swift test "${BUILD[@]}" --skip-build \
    --filter 'SpeedBench/testQuestions' > "$log" 2>&1 || { grep -E 'error|crash' "$log" >&2 || true; fail "a question failed"; }
}

main() {
  local mode="${1:-}" samples="${3:-15}" out
  [[ "$mode" == launch || "$mode" == later ]] || { sed -n '2,16s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 1; }
  export WISP_BENCH="${2:-plan}"
  cd "$ROOT"
  swift build "${BUILD[@]}" --build-tests 2>&1 | grep -E 'error|warning:' >&2 || true
  out="$(mktemp -d)/samples.jsonl"
  if [[ "$mode" == launch ]]; then
    for ((n = 0; n < samples; n++)); do WISP_BENCH_FIRST_REPLY=$n run_test "$out" 1; done
  else
    run_test "$out" "$((samples + 1))"  # the first one is not counted
  fi
  /usr/bin/python3 "$ROOT/scripts/bench-summary.py" "$mode" "$out" "$ROOT/Tests/WispTests/Fixtures/bench.json"
}

main "$@"
