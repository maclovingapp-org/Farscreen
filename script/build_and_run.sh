#!/bin/bash
# Builds Farscreen and launches the real .app bundle.
#
#   ./script/build_and_run.sh              Debug build, quit any running Farscreen, launch it.
#   ./script/build_and_run.sh --release    Build the Release configuration instead.
#   ./script/build_and_run.sh --fixtures   Debug build with the sample library (never touches your data).
#   ./script/build_and_run.sh --background Launch without bringing Farscreen to the front.
#
# DerivedData lives in ~/Library/Developer/Xcode/DerivedData/Farscreen-local (this folder is on an SMB drive).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG=Debug
ARGS=()
OPEN_FLAGS=()
for arg in "$@"; do
  case "$arg" in
    --release) CONFIG=Release ;;
    --fixtures) ARGS+=(-FarscreenFixtures YES) ;;
    --background) OPEN_FLAGS+=(-g) ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) ARGS+=("$arg") ;;
  esac
done
APP="$HOME/Library/Developer/Xcode/DerivedData/Farscreen-local/Build/Products/$CONFIG/Farscreen.app"
mkdir -p "$ROOT/build"
echo "▸ Building ($CONFIG)"
if ! "$ROOT/script/xcbuild.sh" "$CONFIG" build > "$ROOT/build/last-build.log" 2>&1; then
  grep -E "error:" "$ROOT/build/last-build.log" | sort -u | head -40 >&2 || true
  echo "✗ Build failed. Full log: build/last-build.log" >&2
  exit 1
fi
WARNINGS=$( { grep -E "^/.*warning:" "$ROOT/build/last-build.log" || true; } | sort -u | wc -l | tr -d ' ')
echo "✓ Built ($WARNINGS warnings) → $APP"
if pgrep -x Farscreen >/dev/null; then
  osascript -e 'tell application id "com.macloving.farscreen" to quit' >/dev/null 2>&1 || true
  for _ in $(seq 1 50); do pgrep -x Farscreen >/dev/null || break; sleep 0.1; done
fi
open ${OPEN_FLAGS[@]+"${OPEN_FLAGS[@]}"} -n "$APP" --args ${ARGS[@]+"${ARGS[@]}"}
echo "✓ Farscreen launched"
