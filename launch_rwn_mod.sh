#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAUNCH_DIR="$SCRIPT_DIR/launch"

if [ ! -f "$SCRIPT_DIR/build/rwn_boot.pck" ]; then
  echo "[RWN] Building rwn_boot.pck..."
  python3 "$SCRIPT_DIR/build_rwn_pck.py"
fi

cd "$LAUNCH_DIR"
export LC_ALL=C
export LD_LIBRARY_PATH="./steam:./${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LD_PRELOAD="./steam/libsteam_api.so:./steam/steamclient.so${LD_PRELOAD:+:$LD_PRELOAD}"

exec ./tower_networking_inc.x86_64 "$@"
