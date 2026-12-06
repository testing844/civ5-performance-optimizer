#!/usr/bin/env bash
# Civilization V (Brave New World) Performance Optimizer - Linux / Steam Deck Uninstaller
set -euo pipefail

CIV5_DIR=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --civ5-dir) CIV5_DIR="$2"; shift 2 ;;
        -h|--help)
            echo "Usage: $0 [--civ5-dir <path>]"
            exit 0
            ;;
        *) echo "Unknown argument: $1" >&2; exit 1 ;;
    esac
done

if command -v pgrep >/dev/null 2>&1; then
    if pgrep -fi "CivilizationV(_DX11)?\.exe|Civ5XP" >/dev/null 2>&1; then
        echo "WARNING: Civilization V appears to be running. Please close it first and re-run." >&2
        exit 1
    fi
fi

find_civ5_dir() {
    local roots=(
        "$HOME/.local/share/Steam"
        "$HOME/.steam/steam"
        "$HOME/.steam/root"
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
        "$HOME/.var/app/com.valvesoftware.Steam/.steam/steam"
    )
    local libs=()
    for r in "${roots[@]}"; do
        if [[ -d "$r/steamapps" ]]; then
            libs+=("$r/steamapps")
            local vdf="$r/steamapps/libraryfolders.vdf"
            if [[ -f "$vdf" ]]; then
                while IFS= read -r p; do
                    p="${p//\\\\/\/}"
                    [[ -d "$p/steamapps" ]] && libs+=("$p/steamapps")
                done < <(grep -E '"path"' "$vdf" | sed -E 's/.*"path"[[:space:]]+"([^"]+)".*/\1/' || true)
            fi
        fi
    done
    for lib in "${libs[@]}"; do
        local cand="$lib/common/Sid Meier's Civilization V"
        if [[ -d "$cand" ]]; then
            echo "$cand"
            return 0
        fi
    done
    return 1
}

if [[ -z "$CIV5_DIR" ]]; then
    if ! CIV5_DIR="$(find_civ5_dir)"; then
        echo "ERROR: Could not auto-detect Civilization V Steam folder." >&2
        exit 1
    fi
fi

DLL_DST="$CIV5_DIR/Assets/DLC/Expansion2/CvGameCore_Expansion2.dll"
DLL_BAK="$DLL_DST.stock.bak"

if [[ -f "$DLL_BAK" ]]; then
    mv -f "$DLL_BAK" "$DLL_DST"
    echo "Restored stock CvGameCore_Expansion2.dll from backup."
else
    echo "No stock backup found at $DLL_BAK (use Steam -> Verify integrity of game files if needed)."
fi

steamapps="$(cd "$CIV5_DIR/../.." && pwd)"
pfx_docs="$steamapps/compatdata/8930/pfx/drive_c/users/steamuser/Documents/My Games/Sid Meier's Civilization 5"
if [[ -d "$pfx_docs" ]]; then
    for ini in GraphicsSettingsDX11.ini UserSettings.ini config.ini; do
        if [[ -f "$pfx_docs/$ini.orig.bak" ]]; then
            mv -f "$pfx_docs/$ini.orig.bak" "$pfx_docs/$ini"
            echo "Restored $ini from backup."
        fi
    done
fi

echo "Uninstall complete."
