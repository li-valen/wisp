#!/bin/bash
# Prints what Wisp would send to Claude for each proof in Trials/proofs, without sending it.
#
#   scripts/proof-trials.sh           all six
#   scripts/proof-trials.sh 3         only those whose name starts with 3
#
# Each one is shown twice: with only the picture, and with its LaTeX selected. The system prompt is the usual one and is left out.
# Trials/proofs/EXPECTED.md says what the answers should be.

set -euo pipefail

readonly ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
cd "$ROOT"
WISP_TRIALS="$folder/requests.txt" WISP_TRIALS_ONLY="${1:-}" swift test --filter ProofTrials > "$folder/log.txt" 2>&1 \
  || { grep -E 'error|crash' "$folder/log.txt" >&2 || tail -5 "$folder/log.txt" >&2; echo "proof-trials.sh: the requests could not be built" >&2; exit 1; }
cat "$folder/requests.txt"
