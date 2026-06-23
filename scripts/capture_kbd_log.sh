#!/usr/bin/env bash
# Time-boxed capture of the iOS keyboard subsystem log while the user taps a
# text field. Filters live (predicate) so the output stays small.
set -u
SIM="${1:-F969BFE4-C6A3-4D45-B195-58AB370C127A}"
SECS="${2:-150}"
OUT="$HOME/dev/stratagus-ios/build/kbd_log.txt"
: > "$OUT"
PRED='eventMessage CONTAINS[c] "keyboard" OR eventMessage CONTAINS[c] "RTIInput" OR eventMessage CONTAINS[c] "hardware" OR eventMessage CONTAINS[c] "firstResponder" OR eventMessage CONTAINS[c] "InputView"'
xcrun simctl spawn "$SIM" log stream --style compact --predicate "$PRED" >> "$OUT" 2>&1 &
LSPID=$!
sleep "$SECS"
kill "$LSPID" 2>/dev/null
echo "=== capture finished after ${SECS}s ===" >> "$OUT"
