#!/bin/bash
# Times the way from letting go of the keys to the first thing to see and the first spoken word. Offline and silent: the microphone, the
# recognizer, the screen, Claude and the loudspeaker are stand-ins, and everything between them is Wisp's own code.
#
#   scripts/bench.sh launch plan|apiKey [SAMPLES]   the first question after a launch, one new process each
#   scripts/bench.sh later  plan|apiKey [SAMPLES]   later questions in one process
#
# Set these to change the scene. Times are in milliseconds, loudness in decibels below full scale.
#   WISP_BENCH_PAUSE   silence between the last word and letting go (500); negative: still talking
#   WISP_BENCH_HOLD    how long the keys are down (1500, and up to 99 more, different for each question)
#   WISP_BENCH_VOICE, WISP_BENCH_ROOM   average loudness of the voice (-26) and of the room (-55)
#   WISP_BENCH_MIC     how late the microphone hands over its sound (30, as the built-in one says; wireless: 125 and more)
#   WISP_BENCH_FINAL   what the recognizer takes for its final text once the sound has ended (300)
#   WISP_BENCH_RTT, WISP_BENCH_UPLINK   a network for the API key: round trip, megabits per second up (off)
#   WISP_BENCH_MAKING  the natural voice speaks, and takes so long to make 100 letters of speech (off: the macOS voice)
#   WISP_BENCH_HINTS   1 for hints first (0)
#   WISP_BENCH_HEADSTART   0 without the head start (1, as in the app). With it, a question that was asked before the keys were let go
#                      has its first text at once, and "own" times below zero mean that Claude's time was over by then
#   WISP_BENCH_LIST    what reading the 80 controls of the window in front takes, which no question waits for (60)
#   WISP_BENCH_READING what reading the words on a picture takes (300)
#   WISP_BENCH_SCREENS, WISP_BENCH_LOOKUP, WISP_BENCH_CAPTURE   displays (1), finding them (40), each picture (40)

set -euo pipefail

readonly ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly BUILD=(--scratch-path "$ROOT/.build/bench" -c release -j 6 -Xswiftc -enable-testing)

fail() { printf 'bench.sh: %s\n' "$*" >&2; exit 1; }

# Runs a command with its output in a file, and shows the lines that say what went wrong if it fails.
logged() {
  local log="$1" problem="$2"
  shift 2
  "$@" > "$log" 2>&1 || { grep -E 'error|crash' "$log" >&2 || tail -5 "$log" >&2; fail "$problem"; }
}

run_test() {
  WISP_BENCH_OUT="$1" WISP_BENCH_SAMPLES="$2" logged "$1.log" "a question failed" \
    swift test "${BUILD[@]}" --skip-build --filter 'SpeedBench/testQuestions'
}

main() {
  local mode="${1:-}" samples="${3:-15}" folder out
  [[ "$mode" == launch || "$mode" == later ]] || { sed -n '2,/^$/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 1; }
  export WISP_BENCH="${2:-plan}"
  cd "$ROOT"
  folder="$(mktemp -d)"
  out="$folder/samples.jsonl"
  # Without this check the runs would measure whatever was built the last time.
  logged "$folder/build.log" "the build failed" swift build "${BUILD[@]}" --build-tests
  grep 'warning:' "$folder/build.log" >&2 || true
  if [[ "$mode" == launch ]]; then
    for ((n = 0; n < samples; n++)); do WISP_BENCH_FIRST_REPLY=$n run_test "$out" 1; done
  else
    run_test "$out" "$((samples + 1))"  # the first one is not counted
  fi
  /usr/bin/python3 "$ROOT/scripts/bench-summary.py" "$mode" "$out" "$ROOT/Tests/WispTests/Fixtures/bench.json"
}

main "$@"
