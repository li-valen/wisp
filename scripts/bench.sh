#!/bin/bash
# Measures what LiveWatch costs, on pictures drawn in memory. Offline; nothing is captured, clicked or shown.
#
#   scripts/bench.sh               everything, about five minutes
#   scripts/bench.sh TimeTo        only the tests with that in their name
#
# Every line it prints says "simulated". Close other busy apps first: times include waiting for a free core.

set -euo pipefail

readonly ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly CORE="$ROOT/Sources/LiveWatchCore"
readonly LOG="$ROOT/.build/bench.log"

fail() { printf 'bench.sh: %s\n' "$*" >&2; exit 1; }

main() {
  # The bench of a part is only compiled once the part is there, so that the package always builds.
  local flags=(-Xswiftc -enable-testing)
  if [[ -f "$CORE/ChangeWatch.swift" ]]; then flags+=(-Xswiftc -DCHANGE_WATCH); fi
  if [[ -f "$CORE/TargetFollower.swift" ]]; then flags+=(-Xswiftc -DTARGET_FOLLOWER); fi

  cd "$ROOT"
  mkdir -p .build
  LIVEWATCH_BENCH=1 swift test -c release --scratch-path .build/bench -j 6 "${flags[@]}" \
    --filter "(Watch|EarlyCheck)Bench/.*${1:-}" > "$LOG" 2>&1 || { grep -E 'error|failed' "$LOG" >&2 || true; fail "see $LOG"; }
  uptime
  grep '^simulated' "$LOG" || fail "nothing was measured, see $LOG"
}

main "$@"
