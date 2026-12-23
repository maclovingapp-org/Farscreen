#!/bin/bash
# End-to-end smoke test of the real app (Debug build) against local servers, without touching your data:
#  - QEMU's VNC server (a diskless PC showing its BIOS) and FreeRDP's sample RDP server (with NLA),
#  - connects through the app's own session windows and Metal renderer,
#  - drops and restores the VNC server (network drop), simulates sleep and wake,
#  - changes the RDP server's certificate and checks the warning.
# Needs: brew install qemu; script/build-freerdp.sh (for the RDP test server). Prints the event log.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$HOME/Library/Developer/Xcode/DerivedData/Farscreen-local/Build/Products/Debug/Farscreen.app"
LOG="$HOME/Library/Containers/com.macloving.farscreen/Data/Library/Caches/smoke.json"
WORK="$(mktemp -d)"
QEMU=/opt/homebrew/bin/qemu-system-x86_64
RDP="$ROOT/Tools/rdp-test-server"
VNCPORT=19; RDPPORT=33893

start_qemu() { "$QEMU" -display none -nodefaults -vga std -m 64 -monitor none -serial none \
  -object secret,id=pw,data=farscrn1 -vnc 127.0.0.1:$VNCPORT,password-secret=pw >/dev/null 2>&1 & QPID=$!; }
cert() { /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=farscreen-smoke-$1" -keyout "$WORK/$1.key" -out "$WORK/$1.crt" >/dev/null 2>&1; }
start_rdp() { SFREERDP_BIND=127.0.0.1 SFREERDP_SAM_FILE="$WORK/test.sam" "$RDP/sfreerdp-server" --cert="$WORK/$1.crt" --key="$WORK/$1.key" --port=$RDPPORT >/dev/null 2>&1 & RPID=$!; }
cleanup() { kill ${QPID:-} ${RPID:-} 2>/dev/null; pkill -x Farscreen 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT

echo "tester::aad3b435b51404eeaad3b435b51404ee:$("$RDP/winpr-hash" -u tester -p 'Fars3creen!'):::" > "$WORK/test.sam"
cert first; cert second
start_qemu; start_rdp first
sleep 1.5
rm -f "$LOG"
pkill -x Farscreen 2>/dev/null; sleep 0.5
open -g -n "$APP" --args -FarscreenSmoke "Linux VM|vnc|127.0.0.1|59$VNCPORT|farscrn1|linux,Windows Test|rdp|127.0.0.1|$RDPPORT|Fars3creen!|windows"
sleep 12
echo "▸ Network drop: VNC server gone for 5 seconds"
kill $QPID; sleep 5; start_qemu; sleep 12
echo "▸ Sleep and wake"
python3 -c "
import Foundation" 2>/dev/null || true
swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("com.macloving.farscreen.debug.sleepwake"), object: nil, userInfo: nil, deliverImmediately: true)' 2>/dev/null
sleep 14
echo "▸ RDP server comes back with a different certificate"
kill $RPID; sleep 2; start_rdp second; sleep 14
python3 - "$LOG" <<'PY'
import json, sys
events = json.load(open(sys.argv[1]))
t0 = float(events[0]["t"]) if events else 0
for e in events:
    print(f'{float(e["t"]) - t0:6.1f}s  {e["computer"]:<13} {e["kind"]:<10} {e["value"]}')
PY
