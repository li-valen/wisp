#!/bin/bash
# Measures what watching the screen during a task costs, on pictures drawn in memory. Offline; nothing is captured, clicked or shown.
#
#   scripts/watch-bench.sh          everything, about five minutes
#   scripts/watch-bench.sh TimeTo   only the tests with that in their name
#
# Every line it prints says "simulated". Close other busy apps first: times include waiting for a free core.

set -euo pipefail

readonly ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly LOG="$ROOT/.build/watch-bench.log"

fail() { printf 'watch-bench.sh: %s\n' "$*" >&2; exit 1; }

main() {
  cd "$ROOT"
  mkdir -p .build
  LIVEWATCH_BENCH=1 swift test -c release --scratch-path .build/bench -j 6 -Xswiftc -enable-testing \
    --filter "(Watch|Step)Bench/.*${1:-}" > "$LOG" 2>&1 || { grep -E 'error|failed' "$LOG" >&2 || true; fail "see $LOG"; }
  uptime
  grep '^simulated' "$LOG" || fail "nothing was measured, see $LOG"
}

main "$@"
