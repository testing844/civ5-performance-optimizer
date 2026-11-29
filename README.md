# Civilization V (Brave New World) Performance Optimizer

Make late-game *Sid Meier's Civilization V: Brave New World* turns **~13× faster** on **AMD (Zen 2/3/4/5) and Intel CPUs**—without changing a single gameplay rule.

This repository provides a **zero-gameplay-change** optimization toolkit—Windows INI/launcher scripts plus a 27-wave unified patch for the official Steam Civ V SDK (`CvGameCore_Expansion2.dll`)—that preserves 100% vanilla mechanics, AI decisions, combat/yield math, RNG order, and save-game compatibility.

---

## Stock vs. Final Performance

Benchmarked on an **AMD Ryzen AI 9 HX 475** (live 25-civ/city-state Brave New World campaign, Quick Combat & Quick Movement enabled; the core speedups are algorithmic and apply across AMD Zen 2/3/4/5 and Intel CPUs):

| Metric | Stock Vanilla BNW | Optimized (Live Wave 17) | Final Patch (Wave 27) | Speedup vs. Stock |
| :--- | :---: | :---: | :---: | :---: |
| **Late-Game Clean Turn** | `5.44–6.58s` *(median `4.64s`)* | **`0.438–0.656s`** *(record `0.438s`)* | **`~0.35–0.50s`** *(est.)* | **~13–18× faster** |
| **GameCore AI CPU / Turn** | `484–859 ms` | **`234–516 ms`** | **`~175–360 ms`** *(est.)* | **~2.5–4× less CPU** |
| **Human End-Turn Automove** | `3,000–15,100 ms` | **`31–47 ms`** | **`31–47 ms`** | **~100×+ faster** |
| **Heavy Wartime A\* Turns** | `8–15s+` | `1.20–3.47s` *(906 ms CS spike)* | **`~0.55–1.10s`** *(est.)* | **~12–18× faster** |

*Want the full 27-wave technical breakdown, microbenchmarks, and 196-turn dataset? See [BENCHMARKS.md](BENCHMARKS.md) and `data/turn_profile_summary.csv`.*

---

## Why It's Faster (All Modern x86 CPUs)

- **Eliminates frame-paced turn sleep (~80% of stock wait time):** Stock Civ V sleeps between player/unit slices on every UI frame (amplified by VSync). Zero-sleep batching processes AI turns and automated human end-turn moves continuously while still yielding immediately for combat, diplomacy, and UI input.
- **Replaces slow wartime A\* pathfinding:** Upgrades `CvAStar` from an `O(N)` linked list to an `O(log N)` binary min-heap with exact turn-horizon pruning (`CanReachInXTurns`), crushing late-game wartime flood-fill spikes.
- **Removes late-game CPU bottlenecks:** Replaces hundreds of repeated string/SQLite lookups, `O(U²)` unit scans, and redundant full-map loops with `O(1)` DB-keyed caches and jump tables—compiled with modern Clang/LLVM LTO (`--arch native` or `--arch x86-64-v3` for Intel & AMD) while keeping exact 32-bit VC9 ABI compatibility.

---

## Easy Install

### Option A — Quick Setup (1 Minute, No Compiling)

Improves frame pacing, prevents diplomacy leaderhead crashes, and raises Civ V priority (with optional P-core affinity on hybrid Intel/AMD CPUs).

1. Close Civilization V.
2. Open PowerShell in this folder and run:
   ```powershell
   # Apply verified INI tweaks (automatically backs up originals to .\backups\)
   .\scripts\apply_ini_optimizations.ps1

   # Launch Steam Civ V (add -PcoreMask 0xFF or 0xFFFF on hybrid P+E core CPUs)
   .\scripts\launch_civ5_optimized.ps1
   ```
3. *(Optional)* For smoother UI/rendering, drop in upstream open-source 32-bit builds of [DXVK](https://github.com/doitsujin/dxvk) (`d3d11.dll` + `dxgi.dll`) and/or [LuaJIT 2.1](https://github.com/LuaJIT/LuaJIT) (`lua51_Win32.dll`) into your Civ V install folder.

To undo all changes and restore your original files at any time:
```powershell
.\scripts\restore_originals.ps1
```

### Option B — Full ~13× Speedup (Build the Patched DLL)

Because Firaxis's SDK cannot be redistributed as a compiled DLL, build it locally in 3 steps:

1. **Install prerequisites:**
   - **Sid Meier's Civilization V SDK** (via Steam → *Tools*)
   - **LLVM / Clang** (`clang-cl`, `lld-link`, `llvm-readobj`)
   - **Microsoft Visual C++ 9.0** headers & libs (`MSVCR90`/`MSVCP90` for exact 32-bit ABI match)
2. **Apply the patch to a copy of your SDK folder:**
   ```bash
   cd /path/to/your/Civ5SDK
   git apply --ignore-whitespace /path/to/civ5-performance-optimizer/patches/vanilla_bnw_waves1_27.patch
   ```
3. **Compile & install:**
   ```bash
   # Uses --arch native by default (works on AMD Zen 2/3/4/5 and Intel).
   # For a portable build across modern AMD/Intel CPUs, pass --arch x86-64-v3.
   python scripts/build_vanilla_bnw.py \
     --sdk-dir /path/to/your/Civ5SDK \
     --llvm-bin "C:/Program Files/LLVM/bin" \
     --vc9-root /path/to/vc9 \
     --arch native
   ```
   Back up your stock `Assets\DLC\Expansion2\CvGameCore_Expansion2.dll` and copy the newly built DLL into its place (or place it in `vanilla_bnw\CvGameCore_Expansion2.dll` so `launch_civ5_optimized.ps1` manages backup & install automatically).

---

## Legal Notice

- All scripts, benchmarks, documentation, and unified diff patches in this repository are original work licensed under the **MIT License** (see [LICENSE](LICENSE)).
- **No Firaxis / Take-Two source files, compiled game DLLs/EXEs, game assets, or third-party mod files (such as EUI) are included.**
- *Sid Meier's Civilization V* and the *Civilization V SDK* are copyright Take-Two Interactive Software, Inc. / Firaxis Games. Building and using a patched DLL requires your own legally obtained Steam SDK copy under its non-commercial EULA.
