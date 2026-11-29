# Civilization V (Brave New World) Performance Optimizer

Make late-game *Sid Meier's Civilization V: Brave New World* turns **~13× faster** on **AMD and Intel CPUs**—without changing a single gameplay rule.

This repository provides a **zero-gameplay-change** optimization toolkit—prebuilt drop-in DLL releases, 1-click install/uninstall scripts, Windows INI/launcher tweaks, and the full 27-wave SDK patch—preserving 100% vanilla mechanics, AI decisions, combat/yield math, RNG order, and save-game compatibility.

---

## Stock vs. Final Performance

Benchmarked on an **AMD Ryzen AI 9 HX 475** (live 25-civ/city-state Brave New World campaign, Quick Combat & Quick Movement enabled; the core speedups are algorithmic and apply across AMD & Intel CPUs):

| Metric | Stock Vanilla BNW | Optimized (Live Wave 17) | Final Release (Wave 27) | Speedup vs. Stock |
| :--- | :---: | :---: | :---: | :---: |
| **Late-Game Clean Turn** | `5.44–6.58s` *(median `4.64s`)* | **`0.438–0.656s`** *(record `0.438s`)* | **`~0.35–0.50s`** *(est.)* | **~13–18× faster** |
| **GameCore AI CPU / Turn** | `484–859 ms` | **`234–516 ms`** | **`~175–360 ms`** *(est.)* | **~2.5–4× less CPU** |
| **Human End-Turn Automove** | `3,000–15,100 ms` | **`31–47 ms`** | **`31–47 ms`** | **~100×+ faster** |
| **Heavy Wartime A\* Turns** | `8–15s+` | `1.20–3.47s` *(906 ms CS spike)* | **`~0.55–1.10s`** *(est.)* | **~12–18× faster** |

*Want the full 27-wave technical breakdown, microbenchmarks, and 196-turn dataset? See [BENCHMARKS.md](BENCHMARKS.md) and `data/turn_profile_summary.csv`.*

---

## Easy Install — Download Prebuilt DLL (No Compiling Needed)

Pick the build that matches your CPU from **[Releases (`v1.0.0`)](https://github.com/testing844/civ5-performance-optimizer/releases/tag/v1.0.0)**:

| Build | Best For | Relative Speed | Download |
| :--- | :--- | :---: | :--- |
| **`x86-64-v3` (Recommended)** | **All AMD Ryzen (Zen 1–5) & Intel 4th-gen (2013) – Core Ultra** | **100%** *(within 0.3% of `znver5`)* | **[Download `x86-64-v3` (.zip)](https://github.com/testing844/civ5-performance-optimizer/releases/download/v1.0.0/civ5-bnw-optimizer-v1.0.0-x86-64-v3.zip)** |
| **`znver5`** | AMD Ryzen 9000 / Ryzen AI 300–400 (Zen 5 only) | **100%** *(Zen 5 tuned)* | **[Download `znver5` (.zip)](https://github.com/testing844/civ5-performance-optimizer/releases/download/v1.0.0/civ5-bnw-optimizer-v1.0.0-znver5.zip)** |
| **`x86-64-v2` (Legacy)** | Older pre-2013 Intel/AMD CPUs without AVX2 | ~88% *(still ~11–12× faster than stock)* | **[Download `x86-64-v2` (.zip)](https://github.com/testing844/civ5-performance-optimizer/releases/download/v1.0.0/civ5-bnw-optimizer-v1.0.0-x86-64-v2.zip)** |

**Steps (30 seconds):**
1. Close Civilization V.
2. Unzip your chosen download and double-click **`Install.bat`**.
   - Auto-detects your Steam Civ V folder, backs up your stock `CvGameCore_Expansion2.dll`, installs the optimized DLL, and optionally applies the recommended INI tweaks (`WaitForVSync=0`, diplomacy crash guard, Quick Combat/Movement).
3. Launch Civ V normally via Steam!
4. **To revert anytime:** double-click **`Uninstall.bat`** (or use Steam's *Verify integrity of game files*).

> **Notes:**
> - Requires a legitimate Steam copy of *Sid Meier's Civilization V: Brave New World* (`v1.0.3.279`).
> - **Windows 11 Smart App Control:** If Smart App Control is enabled (*On*), Windows may block unsigned community DLLs. If Civ V doesn't start, run `Uninstall.bat` to restore stock immediately (or compile locally below).
> - *(Optional)* For smoother UI/rendering, you can also drop in upstream 32-bit builds of [DXVK](https://github.com/doitsujin/dxvk) (`d3d11.dll` + `dxgi.dll`) and/or [LuaJIT 2.1](https://github.com/LuaJIT/LuaJIT) (`lua51_Win32.dll`).

---

## What It Fixes

- **Eliminates frame-paced turn sleep (~80% of stock wait time):** Stock Civ V sleeps between player/unit slices on every UI frame (amplified by VSync). Zero-sleep batching processes AI turns and automated human end-turn moves continuously while yielding immediately for combat, diplomacy, and UI input.
- **Replaces slow wartime A\* pathfinding:** Upgrades `CvAStar` from an `O(N)` linked list to an `O(log N)` binary min-heap with exact turn-horizon pruning (`CanReachInXTurns`), crushing late-game wartime flood-fill spikes.
- **Removes late-game CPU bottlenecks:** Replaces hundreds of repeated string/SQLite lookups, `O(U²)` unit scans, and redundant full-map loops with `O(1)` DB-keyed caches and jump tables—compiled with Clang/LLVM 20 Full-LTO while keeping exact 32-bit VC9 ABI compatibility.

---

## Zero-Gameplay-Change Verification & Testing Status

**Direct 37-file patch audit** (every changed line reviewed against stock BNW source):

- **0 RNG changes** — `getSorenRand`, `getAsyncRand`, and `getMapRand` are completely untouched.
- **0 save-format changes** — `kStream <<` / `kStream >>` operators are untouched, giving 100% bi-directional save compatibility with stock Civ V.
- **0 rule/formula changes** to combat, yields, happiness, diplomacy, policies, religion, or XML defines; compiled with strict `/fp:precise` (no fast-math drift).

**Equivalence safeguards:**

- `CvAStar`'s min-heap preserves Vanilla's exact LIFO equal-cost tie-breaker (`m_uiOpenSeq`), and `m_iMaxTurns` pruning forces `bReuse = false` so later unbounded queries are unaffected.
- All `O(1)` info-type caches are keyed on `GC.GetGameBuildings()` and auto-invalidate on mod/database reload.
- Single-player zero-sleep batching changes only frame pacing between AI slices (and automated human end-turn moves under Quick Movement), yielding immediately for combat, diplomacy popups, and UI input.

**Honest testing status:**

- **Waves 1–17:** live-played across 50+ turns (T141–T192) on a real campaign with zero crashes.
- **Waves 18–27 (`v1.0.0` releases):** code-audited, exact 10/10 VC9 ABI & 32-bit `LOAD_OK` verified, and bit-exact microbenchmark verified (`0xd4b075272378f558`) — **not yet live-played through a full in-game session**. Reports from other AMD/Intel machines are welcome!

---

## Build from Source (Optional — For Developers / Modders)

If you prefer compiling your own `CvGameCore_Expansion2.dll` from the official Steam SDK:

1. **Prerequisites:** *Sid Meier's Civilization V SDK* (Steam → *Tools*), **LLVM/Clang** (`clang-cl`, `lld-link`, `llvm-readobj`), and **Microsoft Visual C++ 9.0** headers & libs (`MSVCR90`/`MSVCP90`).
2. **Apply the patch to a copy of your SDK folder:**
   ```bash
   cd /path/to/your/Civ5SDK
   git apply --ignore-whitespace /path/to/civ5-performance-optimizer/patches/vanilla_bnw_waves1_27.patch
   ```
3. **Compile:**
   ```bash
   # Pass --arch x86-64-v3 (recommended), --arch znver5, --arch x86-64-v2, or --arch native
   python scripts/build_vanilla_bnw.py \
     --sdk-dir /path/to/your/Civ5SDK \
     --llvm-bin "C:/Program Files/LLVM/bin" \
     --vc9-root /path/to/vc9 \
     --arch x86-64-v3
   ```

---

## Donate

If this saved you hours of late-game waiting, tips are welcome — entirely optional, no strings attached.

| Coin | Address |
| :--- | :--- |
| **BTC** (Bitcoin) | `bc1qvrjtc9xuwnkq32aac493x627m9sgs65akvgsku` |
| **ETH** (Ethereum / EVM, incl. USDC on Base) | `0x5Ab610B2C88438548b03511b943BeBF4C324348e` |
| **XMR** (Monero) | `49uzZZdmksm3HB4XZbR4SpZ4FTcjbFf8zjYXE4NHLVNJTAVNYn7Yw4nZq4MTWQgUJCRRNqKAihf8eBd3f6abevSB4LK7svW` |
| **ZEC** (Zcash, unified — shielded or transparent) | `u1gzfq208q7lsgla5aaay9jhzswtfwq30upy0x58p37t2txrkg59s6c7kf8m3zk5m8pvfujrv6plkuvt4apur6ycgmzctac5s8v8whvxvylz5sclf566rm9736kmppzunl9uepgzgevuyseeqm64y3wfq2vzqhyuyjpxxj2ycdp5ew35ja` |

<details>
<summary>Zcash transparent (t-address) fallback</summary>

`t1Hsou1ejiVawyWkVD2jLhqPCGh1xHEWHan`

Older wallets and exchange withdrawal forms that reject `u1…` unified addresses can send here instead.

</details>

---

## Legal Notice

- All scripts, benchmarks, documentation, and unified diff patches in this repository are original work licensed under the **MIT License** (see [LICENSE](LICENSE)).
- Prebuilt `CvGameCore_Expansion2.dll` release binaries are distributed strictly as a **free, non-commercial Civilization V mod** requiring a legitimate copy of *Sid Meier's Civilization V: Brave New World*, following standard Civ V SDK modding practice.
- **No stock game executables (`CivilizationV_DX11.exe`), Firaxis SDK source files, game assets, or third-party mod files (such as EUI) are distributed.**
- *Sid Meier's Civilization V* and the *Civilization V SDK* are copyright Take-Two Interactive Software, Inc. / Firaxis Games.
