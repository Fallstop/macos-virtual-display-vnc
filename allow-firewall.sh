#!/usr/bin/env bash
# Pre-authorize the embedded macVNC in the macOS application firewall so remote
# hosts (e.g. 10.11.99.1) can connect without an interactive "allow incoming
# connections?" prompt. Run with sudo. Safe to re-run.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FW=/usr/libexec/ApplicationFirewall/socketfilterfw
APP="$ROOT/VirtualVNC.app/Contents/Resources/macVNC.app"

if [[ ! -d "$APP" ]]; then
  echo "Build the app first (./build.sh) - not found: $APP" >&2
  exit 1
fi

sudo "$FW" --add "$APP"
sudo "$FW" --unblockapp "$APP"
echo "macVNC is now allowed through the firewall."
