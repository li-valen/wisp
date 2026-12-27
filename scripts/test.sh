#!/bin/sh
# Builds and tests, one build at a time on this Mac.
cd "$(dirname "$0")/.." || exit 1
exec swift test -j 6 "$@"
