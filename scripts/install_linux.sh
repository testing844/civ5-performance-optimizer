#!/usr/bin/env bash
# Civilization V (Brave New World 1.0.3.279) Performance Optimizer - Linux / Steam Deck Installer (Proton)
#
# Why Proton? Aspyr's native Linux port (Civ5XP) statically links CvGameCore into the binary
# and cannot load custom .so or .dll GameCore modules. On Linux & Steam Deck, all Civ V DLL
# mods/optimizers run via Steam Play (Proton) using the universal Win32 CvGameCore_Expansion2.dll.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$SCRIPT_DIR"
if [[ ! -f "$ROOT_DIR/CvGameCore_Expansion2.dll" && -f "$SCRIPT_DIR/../CvGameCore_Expansion2.dll" ]]; then
    ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
fi
DLL_SRC="$ROOT_DIR/CvGameCore_Expansion2.dll"

CIV5_DIR=""
INI_MODE="prompt"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --civ5-dir)  CIV5_DIR="$2"; shift 2 ;;
        --apply-ini) INI_MODE="apply"; shift ;;
        --skip-ini)  INI_MODE="skip"; shift ;;
        -h|--help)
            echo "Usage: $0 [--civ5-dir <path>] [--apply-ini | --skip-ini]"
            exit 0
            ;;
        *) echo "Unknown argument: $1" >&2; exit 1 ;;
    esac
done

if [[ ! -f "$DLL_SRC" ]]; then
    echo "ERROR: Missing CvGameCore_Expansion2.dll next to installer ($DLL_SRC)" >&2
    exit 1
fi

if command -v pgrep >/dev/null 2>&1; then
    if pgrep -xi "Civ5XP" >/dev/null 2>&1 || pgrep -fi "CivilizationV(_DX11)?\.exe" >/dev/null 2>&1; then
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

find_proton_docs_dir() {
    local civ_dir="$1"
    local steamapps
    steamapps="$(cd "$civ_dir/../.." && pwd)"
    local pfx_docs="$steamapps/compatdata/8930/pfx/drive_c/users/steamuser/Documents/My Games/Sid Meier's Civilization 5"
    if [[ -d "$pfx_docs" ]]; then
        echo "$pfx_docs"
        return 0
    fi
    for r in "$HOME/.local/share/Steam" "$HOME/.steam/steam" "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"; do
        local alt="$r/steamapps/compatdata/8930/pfx/drive_c/users/steamuser/Documents/My Games/Sid Meier's Civilization 5"
        if [[ -d "$alt" ]]; then
            echo "$alt"
            return 0
        fi
    done
    return 1
}

if [[ -z "$CIV5_DIR" ]]; then
    if ! CIV5_DIR="$(find_civ5_dir)"; then
        echo "ERROR: Could not auto-detect Civilization V Steam folder." >&2
        echo "Re-run with: $0 --civ5-dir \"/path/to/steamapps/common/Sid Meier's Civilization V\"" >&2
        exit 1
    fi
fi

DLL_DST="$CIV5_DIR/Assets/DLC/Expansion2/CvGameCore_Expansion2.dll"
DLL_BAK="$DLL_DST.stock.bak"

if [[ ! -f "$DLL_DST" ]]; then
    if [[ -f "$CIV5_DIR/Civ5XP" ]]; then
        cat <<'EOF' >&2
ERROR: Detected Aspyr's native Linux build (Civ5XP), which statically links CvGameCore
and CANNOT load custom DLLs or .so libraries.

To use this bit-exact optimizer on Linux / Steam Deck (same method as Vox Populi):
  1. Open Steam -> right-click "Sid Meier's Civilization V" -> Properties -> Compatibility
  2. Check "Force the use of a specific Steam Play compatibility tool"
  3. Select "Proton Experimental" (or Proton 9.0+)
  4. Let Steam download the Windows binaries, then re-run this installer!
EOF
        exit 1
    fi
    echo "ERROR: Could not find Brave New World DLL at: $DLL_DST" >&2
    exit 1
fi

echo "Found Civ V (Proton/Windows build): $CIV5_DIR"

if [[ ! -f "$DLL_BAK" ]]; then
    cp -p "$DLL_DST" "$DLL_BAK"
    echo "Backed up stock DLL to: $DLL_BAK"
else
    echo "Existing stock backup preserved: $DLL_BAK"
fi

cp "$DLL_SRC" "$DLL_DST"

if command -v sha256sum >/dev/null 2>&1; then
    SRC_SHA="$(sha256sum "$DLL_SRC" | awk '{print toupper($1)}')"
    DST_SHA="$(sha256sum "$DLL_DST" | awk '{print toupper($1)}')"
    if [[ "$SRC_SHA" != "$DST_SHA" ]]; then
        echo "ERROR: SHA-256 verification failed ($SRC_SHA != $DST_SHA)" >&2
        exit 1
    fi
    echo "Installed CvGameCore_Expansion2.dll (SHA-256 verified: $DST_SHA)"
else
    echo "Installed CvGameCore_Expansion2.dll"
fi

apply_ini_key() {
    local file="$1" key="$2" val="$3"
    [[ -f "$file" ]] || return 0
    [[ -f "$file.orig.bak" ]] || cp -p "$file" "$file.orig.bak"
    if grep -qE "^[[:space:]]*${key}[[:space:]]*=" "$file"; then
        sed -i -E "s|^([[:space:]]*${key}[[:space:]]*=[[:space:]]*)[^[:cntrl:]]*|\1${val}|" "$file"
    fi
}

if [[ "$INI_MODE" == "prompt" && -t 0 ]]; then
    read -r -p "Apply recommended Proton INI tweaks (WaitForVSync=0, leaderhead crash guard, Quick Combat/Move)? [y/N] " ans
    [[ "$ans" =~ ^[Yy]$ ]] && INI_MODE="apply" || INI_MODE="skip"
fi

if [[ "$INI_MODE" == "apply" ]]; then
    if DOCS_DIR="$(find_proton_docs_dir "$CIV5_DIR")"; then
        echo "Applying recommended INI tweaks in: $DOCS_DIR"
        apply_ini_key "$DOCS_DIR/GraphicsSettingsDX11.ini" "WaitForVSync" "0"
        apply_ini_key "$DOCS_DIR/GraphicsSettingsDX11.ini" "LeaderQuality" "1"
        apply_ini_key "$DOCS_DIR/UserSettings.ini" "QuickCombat" "1"
        apply_ini_key "$DOCS_DIR/UserSettings.ini" "QuickMovement" "1"
        apply_ini_key "$DOCS_DIR/UserSettings.ini" "SkipIntroVideo" "1"
        echo "INI tweaks applied (originals backed up to *.orig.bak)."
    else
        echo "Note: Proton compatdata prefix not initialized yet. Launch Civ V once via Proton, then re-run with --apply-ini if desired."
    fi
fi

echo ""
echo "Done! Launch Civilization V through Steam (with Proton enabled)."
echo "To revert anytime, run ./uninstall_linux.sh (or Verify integrity of game files in Steam)."
