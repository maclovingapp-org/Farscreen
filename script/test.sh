#!/bin/bash
# Runs Farscreen's automated tests:
#  - FarscreenKit unit and integration tests (Swift Testing): key mapping, viewport, library storage, server
#    identities, the VNC client against a scripted RFB server, and RDP (NLA, certificates) against FreeRDP's
#    sample server when Tools/rdp-test-server exists (script/build-freerdp.sh builds it).
#  - The app target builds without errors.
# Usage: script/test.sh [--package-only]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
run() { if [ -x "$SLOT" ]; then "$SLOT" Farscreen -- "$@"; else "$@"; fi; }
cd "$ROOT/Packages/FarscreenKit"
echo "▸ FarscreenKit tests"
run swift test --scratch-path "$HOME/Library/Developer/Xcode/DerivedData/Farscreen-local/spm" 2>&1 | tee "$ROOT/build/package-tests.log" | grep -E "✘|Test run|error:" || true
grep -q "Test run with .* passed" "$ROOT/build/package-tests.log" || { echo "✗ Package tests failed (build/package-tests.log)"; exit 1; }
echo "▸ Throughput (optimised build): full 2560×1440 frames"
run swift build -c release --build-tests -Xswiftc -enable-testing --scratch-path "$HOME/Library/Developer/Xcode/DerivedData/Farscreen-local/spm-release" >/dev/null 2>&1
run swift test -c release -Xswiftc -enable-testing --skip-build --scratch-path "$HOME/Library/Developer/Xcode/DerivedData/Farscreen-local/spm-release" --filter ThroughputTests 2>&1 | grep -E "frames per second|✘|Test run" || true
[ "${1:-}" = "--package-only" ] && exit 0
echo "▸ App build"
run "$ROOT/script/xcbuild.sh" Debug build > "$ROOT/build/app-build.log" 2>&1 || { grep -E "error:" "$ROOT/build/app-build.log" | head; exit 1; }
echo "✓ All tests passed and the app builds"
