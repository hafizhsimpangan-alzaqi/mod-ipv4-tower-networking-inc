#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -d "$SCRIPT_DIR/AuthorName-RealWorldNetworking" ]; then
  REPO_ROOT="$SCRIPT_DIR"
elif [ -d "$SCRIPT_DIR/../AuthorName-RealWorldNetworking" ]; then
  REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
else
  REPO_ROOT="$SCRIPT_DIR"
fi

CACHE_FILE="$REPO_ROOT/rwn_game_dir.txt"
LAUNCH_DIR="$REPO_ROOT/launch"
BOOT_PCK="$REPO_ROOT/build/rwn_boot.pck"
if [ ! -f "$BOOT_PCK" ] && [ -f "$SCRIPT_DIR/rwn_boot.pck" ] && [ ! -f "$REPO_ROOT/build_rwn_pck.py" ]; then
  BOOT_PCK="$SCRIPT_DIR/rwn_boot.pck"
fi

GAME_DIR=""
GAME_EXE_PATH=""
MAIN_PCK_PATH=""

_is_internal_dir() {
  local d="$1"
  case "$d" in
    "$LAUNCH_DIR"|"$LAUNCH_DIR"/*|"$REPO_ROOT/build"|"$REPO_ROOT/build"/*) return 0 ;;
  esac
  return 1
}

_probe_game_dir() {
  local raw="$1"
  local allow_custom_pck="${2:-0}"
  [ -n "$raw" ] || return 1

  local dir=""
  local custom_pck=""
  if [ -f "$raw" ]; then
    dir="$(cd "$(dirname "$raw")" && pwd)"
    if [[ "$raw" == *.pck ]] && [ "$(basename "$raw")" != "rwn_boot.pck" ] && [ "$allow_custom_pck" = "1" ]; then
      custom_pck="$dir/$(basename "$raw")"
    fi
  elif [ -d "$raw" ]; then
    dir="$(cd "$raw" && pwd)"
  else
    return 1
  fi

  local cand sub exe pck exe_name pck_name
  for cand in "$dir" "$dir/game"; do
    [ -d "$cand" ] || continue
    _is_internal_dir "$cand" && continue

    exe=""
    for exe_name in "tower_networking_inc.x86_64" "Tower Networking Inc.x86_64"; do
      if [ -f "$cand/$exe_name" ]; then
        exe="$cand/$exe_name"
        break
      fi
    done
    [ -n "$exe" ] || continue

    pck="$custom_pck"
    if [ -z "$pck" ]; then
      for pck_name in "Tower Networking Inc.pck" "tower_networking_inc.pck"; do
        if [ -f "$cand/$pck_name" ]; then
          pck="$cand/$pck_name"
          break
        fi
      done
    fi
    if [ -n "$pck" ] && [ -f "$pck" ]; then
      GAME_DIR="$cand"
      GAME_EXE_PATH="$exe"
      MAIN_PCK_PATH="$pck"
      return 0
    fi
  done
  return 1
}

_save_cache() {
  local gdir="$1"
  case "$gdir" in
    /tmp/*|/var/tmp/*) return 0 ;;
  esac
  _is_internal_dir "$gdir" && return 0
  printf '%s\n' "$gdir" > "$CACHE_FILE" 2>/dev/null || true
}

_parse_vdf_paths() {
  local vdf="$1"
  [ -f "$vdf" ] || return 0
  sed -n 's/^[[:space:]]*"path"[[:space:]]*"\([^"]*\)".*/\1/p' "$vdf" | sed 's|\\\\|/|g'
}

_discover_game() {
  local arg_path="${1:-}"

  # 1. CLI argument / drag-and-drop
  if [ -n "$arg_path" ] && _probe_game_dir "$arg_path" 1; then
    _save_cache "$GAME_DIR"
    return 0
  fi

  # 2. Environment variables
  if [ -n "${RWN_BASE_PCK:-}" ] && _probe_game_dir "$RWN_BASE_PCK" 1; then
    [ -f "$CACHE_FILE" ] || _save_cache "$GAME_DIR"
    return 0
  fi
  if [ -n "${RWN_GAME_DIR:-}" ] && _probe_game_dir "$RWN_GAME_DIR" 0; then
    [ -f "$CACHE_FILE" ] || _save_cache "$GAME_DIR"
    return 0
  fi

  # 3. Local user cache
  if [ -f "$CACHE_FILE" ]; then
    local cached
    cached="$(head -n 1 "$CACHE_FILE" | tr -d '\r')"
    if [ -n "$cached" ] && _probe_game_dir "$cached" 0; then
      return 0
    fi
  fi

  # 4. Current, parent, and sibling directories
  local d
  for d in \
    "$SCRIPT_DIR" \
    "$REPO_ROOT" \
    "$REPO_ROOT/.." \
    "$REPO_ROOT/../Tower Networking Inc" \
    "$REPO_ROOT/../Tower Networking Inc."; do
    if _probe_game_dir "$d" 0; then
      _save_cache "$GAME_DIR"
      return 0
    fi
  done

  # 5. Steam auto-discovery (standard, local share, Flatpak + libraryfolders.vdf) & common game folders
  local steam_roots=(
    "$HOME/.steam/steam"
    "$HOME/.steam/root"
    "$HOME/.local/share/Steam"
    "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
  )
  local sroot lib gname
  for sroot in "${steam_roots[@]}"; do
    [ -d "$sroot" ] || continue
    while IFS= read -r lib; do
      [ -n "$lib" ] || continue
      for gname in "Tower Networking Inc" "Tower Networking Inc."; do
        if _probe_game_dir "$lib/steamapps/common/$gname" 0; then
          _save_cache "$GAME_DIR"
          return 0
        fi
      done
    done < <(printf '%s\n' "$sroot"; _parse_vdf_paths "$sroot/steamapps/libraryfolders.vdf")
  done

  for d in \
    "$HOME/Games/Tower Networking Inc" \
    "$HOME/Games/Tower Networking Inc." \
    "$HOME/games/Tower Networking Inc" \
    "$HOME/games/Tower Networking Inc." \
    "$HOME/game/Tower Networking Inc" \
    "$HOME/game/Tower Networking Inc." \
    "$HOME/.local/share/Games/Tower Networking Inc" \
    "$HOME/.local/share/Games/Tower Networking Inc."; do
    if _probe_game_dir "$d" 0; then
      _save_cache "$GAME_DIR"
      return 0
    fi
  done

  # 6. One-time interactive fallback
  if [ "${RWN_SELFTEST:-0}" != "1" ]; then
    local picked=""
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
      if command -v zenity >/dev/null 2>&1; then
        picked="$(zenity --file-selection --title="Select Tower Networking Inc. executable" --file-filter="Tower Networking Inc | tower_networking_inc.x86_64 *.x86_64 *.pck" 2>/dev/null || true)"
      elif command -v kdialog >/dev/null 2>&1; then
        picked="$(kdialog --getopenfilename "$HOME" "tower_networking_inc.x86_64 *.x86_64 *.pck" 2>/dev/null || true)"
      fi
    fi
    if [ -z "$picked" ] && [ -t 0 ]; then
      echo "[RWN] Tower Networking Inc. installation was not auto-detected."
      printf "[RWN] Enter path to game folder or tower_networking_inc.x86_64: "
      IFS= read -r picked || true
      picked="${picked%\"}"
      picked="${picked#\"}"
      picked="${picked%\'}"
      picked="${picked#\'}"
    fi
    if [ -n "$picked" ] && _probe_game_dir "$picked" 1; then
      _save_cache "$GAME_DIR"
      return 0
    fi
  fi

  return 1
}

ARG_PATH=""
if [ $# -ge 1 ] && [[ "$1" != -* ]] && [ -e "$1" ]; then
  ARG_PATH="$1"
  shift
fi

if ! _discover_game "$ARG_PATH"; then
  echo "[RWN] ERROR: Could not locate Tower Networking Inc. installation." >&2
  echo "[RWN] Pass the game folder/executable as an argument or set RWN_GAME_DIR." >&2
  exit 1
fi

echo "[RWN] Using game directory: $GAME_DIR"

# Auto-build if rwn_boot.pck is missing or older than mod sources.
NEED_BUILD=0
if [ ! -f "$BOOT_PCK" ]; then
  NEED_BUILD=1
elif [ -f "$REPO_ROOT/build_rwn_pck.py" ]; then
  if [ "$REPO_ROOT/build_rwn_pck.py" -nt "$BOOT_PCK" ]; then
    NEED_BUILD=1
  elif [ -n "$(find "$REPO_ROOT/AuthorName-RealWorldNetworking" -type f -newer "$BOOT_PCK" -print -quit 2>/dev/null)" ]; then
    NEED_BUILD=1
  fi
fi

if [ "$NEED_BUILD" = "1" ]; then
  if [ ! -f "$REPO_ROOT/build_rwn_pck.py" ]; then
    echo "[RWN] ERROR: $BOOT_PCK is missing and build_rwn_pck.py was not found." >&2
    exit 1
  fi
  PY_BIN=""
  if command -v python3 >/dev/null 2>&1; then
    PY_BIN="python3"
  elif command -v python >/dev/null 2>&1; then
    PY_BIN="python"
  else
    echo "[RWN] ERROR: Python 3 is required to build rwn_boot.pck." >&2
    echo "[RWN] Install Python 3 (e.g. 'sudo apt install python3' or 'sudo dnf install python3') and re-run." >&2
    exit 1
  fi
  echo "[RWN] Building $BOOT_PCK..."
  "$PY_BIN" "$REPO_ROOT/build_rwn_pck.py" --base-pck "$MAIN_PCK_PATH" --output "$BOOT_PCK"
fi

# Stage non-destructive launch directory.
mkdir -p "$LAUNCH_DIR"
EXE_NAME="$(basename "$GAME_EXE_PATH")"
EXE_BASE="${EXE_NAME%.*}"

# Clear stale symlinks so old paths/installations don't linger.
for existing in "$LAUNCH_DIR"/*; do
  [ -e "$existing" ] || [ -L "$existing" ] || continue
  if [ -L "$existing" ]; then
    rm -f "$existing"
  fi
done

# Stage executable via hardlink (or copy) so /proc/self/exe resolves inside $LAUNCH_DIR.
STAGED_EXE="$LAUNCH_DIR/$EXE_NAME"
NEED_EXE_STAGE=1
if [ -f "$STAGED_EXE" ] && [ ! -L "$STAGED_EXE" ]; then
  SRC_STAT="$(stat -Lc '%s:%Y' "$GAME_EXE_PATH" 2>/dev/null || echo src)"
  DST_STAT="$(stat -Lc '%s:%Y' "$STAGED_EXE" 2>/dev/null || echo dst)"
  [ "$SRC_STAT" = "$DST_STAT" ] && NEED_EXE_STAGE=0
fi
if [ "$NEED_EXE_STAGE" = "1" ]; then
  rm -f "$STAGED_EXE"
  ln "$GAME_EXE_PATH" "$STAGED_EXE" 2>/dev/null || cp -p "$GAME_EXE_PATH" "$STAGED_EXE"
  chmod +x "$STAGED_EXE" 2>/dev/null || true
fi

for item in "$GAME_DIR"/*.so "$GAME_DIR"/*.so.*; do
  [ -e "$item" ] || continue
  ln -sfn "$item" "$LAUNCH_DIR/$(basename "$item")"
done

for item in localizations override.cfg resources.pck steam steam_appid.txt; do
  if [ -e "$GAME_DIR/$item" ]; then
    ln -sfn "$GAME_DIR/$item" "$LAUNCH_DIR/$item"
  fi
done

if [ ! -e "$LAUNCH_DIR/steam_appid.txt" ]; then
  printf '2939600\n' > "$LAUNCH_DIR/steam_appid.txt"
fi

ln -sfn "$MAIN_PCK_PATH" "$LAUNCH_DIR/base_game.pck"
ln -sfn "$BOOT_PCK" "$LAUNCH_DIR/${EXE_BASE}.pck"

cd "$LAUNCH_DIR"
export LC_ALL=C
export RWN_GAME_DIR="$GAME_DIR"
export RWN_BASE_PCK="${RWN_BASE_PCK:-$MAIN_PCK_PATH}"
export LD_LIBRARY_PATH="./steam:./${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

PRELOAD_LIBS=""
for so_lib in "./steam/libsteam_api.so" "./steam/steamclient.so"; do
  if [ -f "$so_lib" ]; then
    PRELOAD_LIBS="${PRELOAD_LIBS:+$PRELOAD_LIBS:}$so_lib"
  fi
done
if [ -n "$PRELOAD_LIBS" ]; then
  export LD_PRELOAD="$PRELOAD_LIBS${LD_PRELOAD:+:$LD_PRELOAD}"
fi

exec "./$EXE_NAME" "$@"
