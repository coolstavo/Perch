#!/bin/zsh
# Builds Perch, then captures the demo screens with different tints into shots/.
# Used by the Screenshots workflow; on your own Mac it changes Perch's tint settings.
set -euo pipefail
cd "$(dirname "$0")/.."
./build.sh
mkdir -p shots
D=local.personal.perch
defaults write $D engine -string apple
defaults write $D hoverOpen -bool false

demo() { curl -fsS "http://127.0.0.1:47821/debug/demo?tab=$1" >/dev/null; sleep 4; }

# name, tint, hue, strength, tabs to capture
shoot() {
  pkill -x Perch 2>/dev/null && sleep 1 || true
  defaults write $D tint -string "$2"
  defaults write $D tintHue -float "$3"
  defaults write $D tintStrength -float "$4"
  defaults write $D tintClosed -bool true
  open Perch.app
  for i in {1..30}; do curl -fsS "http://127.0.0.1:47821/debug/demo?tab=closed" >/dev/null 2>&1 && break; sleep 1; done
  if ! curl -fsS "http://127.0.0.1:47821/debug/demo?tab=closed" >/dev/null 2>&1; then
    echo "Perch is not answering on 47821"
    pgrep -lx Perch || echo "Perch is not running"
    lsof -nP -iTCP:47821 || true
    screencapture -x shots/diagnose.png || true
    sample Perch 2 -file shots/sample.txt >/dev/null 2>&1 || true
    head -80 shots/sample.txt || true
    log show --last 2m --predicate 'process == "Perch"' --style compact | tail -40 || true
    exit 1
  fi
  sleep 3
  for tab in ${=5}; do
    demo "$tab"
    screencapture -x "shots/$1-$tab.png"
  done
}

shoot off    off    0.6  0.35 "nook"
shoot accent accent 0.6  0.35 "nook closed"
shoot blue   custom 0.6  0.4  "nook settings closed"
shoot pink   custom 0.9  0.4  "nook closed"
shoot green  custom 0.38 0.35 "nook"
pkill -x Perch || true
ls -l shots
