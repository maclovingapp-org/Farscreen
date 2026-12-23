#!/bin/bash
# xcodebuild for Farscreen with the standard flags: DerivedData off the SMB drive, automatic signing with the
# team's API key. Usage: script/xcbuild.sh <Debug|Release> [extra xcodebuild args…] [action]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-Debug}"; shift || true
KEY="${ASC_KEY_PATH:-}"
AUTH=()
[ -f "$KEY" ] && AUTH=(-authenticationKeyPath "$KEY" -authenticationKeyID "${ASC_KEY_ID:-}" -authenticationKeyIssuerID "${ASC_ISSUER_ID:-}")
cd "$ROOT"
exec xcodebuild -project Farscreen.xcodeproj -scheme Farscreen -configuration "$CONFIG" \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/Farscreen-local" -destination 'platform=macOS' \
  -allowProvisioningUpdates "${AUTH[@]}" "$@"
