# Civilization V (Brave New World) Performance Optimizer

A drop-in `CvGameCore_Expansion2.dll` for **Sid Meier's Civilization V: Brave New World (`v1.0.3.279`)** that accelerates AI turn processing by **2.76×–7.00×** while preserving **100% bit-exact turn-by-turn replication** of Steam Stock `1.0.3.279` — verified across **200 consecutive turns from Turn 0** plus late-game wartime saves with **`0 / 5,300` diffs**.

Works on **Windows (all x86/x64 CPUs)** and **Linux / Steam Deck (via Steam Play / Proton)**.

---

## Bit-Exact Turn-by-Turn Verification (Zero Gameplay Changes)

Most performance mods claim "zero gameplay changes" by inspection alone. In Civilization V, that is not enough: even a single tie-break change in A\* pathfinding, an SSE2 vs x87 floating-point rounding difference, or a delayed asynchronous EXE message shifts Civ V's sequential RNG stream and causes empires, wars, cities, and units to diverge rapidly within a few turns.

To **prove** that turn-by-turn evolution is identical to untouched **Steam Stock `1.0.3.279`**, every release is gated by an automated multi-turn determinism test suite (`tests/verify_determinism.py`):

1. **Same starting save, identical inputs:** Launches Civilization V DX11 with untouched Steam Stock `1.0.3.279` vs the optimized DLL from the exact same `.Civ5Save` using `Game.SetAIAutoPlay`.
2. **Every single turn checked independently (not just Turn 200):** A read-only `TurnProcessing.lua` hook logs a full state snapshot (`DETCHECK`) at the start of **every turn `T0, T1, T2, …, T200`** for **all 25 alive/ever-alive players** (major civs, city-states, and barbarians):
   - Score, Gold, Science, Culture, Faith, Excess Happiness, Current Research Tech
   - Every city's exact `(x, y, population, current production item, production progress, damage)`
   - Every unit's exact `(unit type, x, y, damage, XP)`
3. **Zero-tolerance gate:** Any single field differing on any player on any turn fails the suite (`exit 1`).

### Verified Results (`v1.1.1` — Wave 31 vs Steam Stock `1.0.3.279`)

| Verification Suite | Turns Checked | Player-Turn Snapshots | Steam Stock `1.0.3.279` | Optimized (`v1.1.1`) | Speedup | Turn-by-Turn Diffs |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Control (Stock Run 1 vs Stock Run 2)** | `T177 → T187` | `275` | `78.83s` (`7.88s/t`) | `78.83s` (`7.88s/t`) | `1.00×` | **`0 / 275`** |
| **Early Game (from Turn 0)** | `T0 → T50` | `1,275` | `304.62s` (`6.09s/t`) | `43.50s` (`0.87s/t`) | **`7.00×`** | **`0 / 1,275`** |
| **Full 200-Turn Campaign (from Turn 0)** | `T0 → T200` | `5,025` | `2,169.78s` (`10.85s/t`) | `784.81s` (`3.92s/t`) | **`2.76×`** | **`0 / 5,025`** |
| **Late-Game Wartime (Quick Combat/Move ON)** | `T177 → T187` | `275` | `78.83s` (`7.88s/t`) | `25.44s` (`2.54s/t`) | **`3.10×`** | **`0 / 275`** |

### Why Bit-Exact Replication Required Rebuilding From First Principles

Testing against Steam Stock `1.0.3.279` caught **six** subtle sources of divergence that would otherwise go unnoticed without multi-turn turn-by-turn diffing:

1. **Official Steam `1.0.3.279` SDK rebase:** Older GitHub SDK mirrors (`1.0.3.144`) lacked Firaxis's `1.0.3.276/279` patches (e.g. `CvEraInfo::getWarmongerPercent()`). Rebasing onto Steam's official SDK (`AppID 16830`) aligned all game logic.
2. **Native MSVC 2008 (`VC9`, `/fp:strict`) x87 floating-point parity:** Even *unpatched* `1.0.3.279` source compiled with Clang/LLVM (SSE2 64-bit FP) diverged from Steam Stock on Turn 178 due to 80-bit x87 vs 64-bit SSE2 rounding. Building with Firaxis's native MSVC 2008 `/fp:strict` achieves `0 / 5,300` diffs **and** produces one universal x86 binary that runs on every CPU (no AVX2 required).
3. **A\* open-list tie-breaking (`CvAStar.cpp`):** Replacing the open list with a pure-LIFO binary heap altered equal-cost path tie-breaking vs stock head-LIFO/tail-FIFO; restoring exact stock linked-list ordering while keeping contiguous 64B-aligned 1D node pools and linear closed-node resets eliminated all pathing diffs.
4. **Barbarian Zone of Control (`CvUnitMovement.cpp`):** Guarding `eNodeOwner == eUnitOwner` accidentally skipped Barbarians exerting ZOC on other Barbarians (caught on Turn 20); fixed with `eUnitOwner != BARBARIAN_PLAYER`.
5. **Asynchronous EXE message flushing (`CvGame.cpp`):** Zero-sleep AI turn batching delayed `gDLL->send*` packets (City-State gold/unit tribute, pledges of protection, buyouts, faith-purchase resets, spaceship launches, human deals, and `sendTurnUnready`) past their original turn slice (caught at Turn 23 when Inca missed +65 Gold tribute). Added `CvGame::NotifyPendingExeMessage()` / `ConsumePendingExeMessage()` to yield back to the EXE immediately on any queued packet (~0ms average overhead).
6. **A\* turn-horizon closed-node pruning (`CvAStar.cpp`):** Skipping `CreateChildren()` at an `m_iMaxTurns` boundary left closed nodes with 0 children that later cheaper paths (`UpdateParents`) could not expand (caught at Turn 83 on a Scout path); removing it fixed Turn 83 and restored full `bReuse` path caching.

See [`BENCHMARKS.md`](BENCHMARKS.md) for the complete turn-bucket breakdown and QPC profiling data.

---

## Quick Install (Windows)

1. Download **`civ5-bnw-optimizer-v1.1.1-universal-x86.zip`** from the [Releases](https://github.com/testing844/civ5-performance-optimizer/releases) page.
2. Close Civilization V and extract the zip to any folder.
3. Double-click **`Install.bat`**:
   - Auto-detects your Steam Civ V installation (including secondary Steam libraries).
   - Backs up your stock DLL to `CvGameCore_Expansion2.dll.stock.bak`.
   - Installs the bit-exact verified `CvGameCore_Expansion2.dll` and checks its SHA-256 hash.
   - Optionally applies recommended INI tweaks (`WaitForVSync=0`, leaderhead crash guard, Quick Combat/Movement).
4. Launch Civilization V normally through Steam.

To revert anytime, double-click **`Uninstall.bat`** (or use Steam → *Properties* → *Installed Files* → *Verify integrity of game files*).

---

## Quick Install (Linux & Steam Deck via Steam Play / Proton)

> **Why Proton instead of a native `.so`?**
> Aspyr's native Linux port (`Civ5XP`) statically links `CvGameCore` directly into the closed-source executable and **cannot load external `.so` or `.dll` GameCore libraries** (this is the same reason *Vox Populi* and all other Civ V DLL mods require Proton on Linux). Furthermore, Firaxis's official SDK only ships Windows `.lib` dependencies (`FireWorksWin32.lib`, etc.). Under Steam Play / Proton, our universal Win32 x86 `CvGameCore_Expansion2.dll` runs natively out-of-the-box with full bit-exact determinism and no AVX2 requirement (works on Steam Deck Zen 2, laptops, and desktops).

1. **Switch Civilization V to Steam Play / Proton:**
   - Open Steam → right-click **Sid Meier's Civilization V** → **Properties** → **Compatibility**.
   - Check *"Force the use of a specific Steam Play compatibility tool"* and select **Proton Experimental** (or **Proton 9.0+**).
   - Let Steam download the Windows binaries.
2. **Download & run the Linux installer:**
   Download **`civ5-bnw-optimizer-v1.1.1-linux-proton.tar.gz`** from [Releases](https://github.com/testing844/civ5-performance-optimizer/releases) (or extract the universal zip) and run:
   ```bash
   tar -xzf civ5-bnw-optimizer-v1.1.1-linux-proton.tar.gz
   cd civ5-bnw-optimizer-v1.1.1
   ./install_linux.sh
   ```
   - Auto-detects Steam, Steam Deck, Flatpak Steam, secondary `libraryfolders.vdf` libraries (including SD cards), and the Proton `compatdata/8930` prefix.
   - Detects if you are still on Aspyr's native `Civ5XP` build and guides you to enable Proton.
   - Backs up the stock DLL (`CvGameCore_Expansion2.dll.stock.bak`), verifies SHA-256, and optionally applies the recommended INI tweaks inside the Proton prefix.
3. To revert anytime: `./uninstall_linux.sh`.

---

## What Was Optimized (Waves 1–31)

- **Zero-sleep Single-Player AI turn-slice batching (`CvGame.cpp`):** Eliminates the EXE's ~109.4ms inter-slice sleep between AI turns while yielding immediately on any queued `gDLL->send*` message (including human `sendTurnUnready`), blocking diplomacy, busy animations, or the 3000ms responsiveness cap.
- **Pathfinding & Movement (`CvAStar.cpp`, `CvUnitMovement.cpp`):** 64B-aligned contiguous 1D node pools, cache-linear `m_closedNodes` reset vector, branchless hex neighbor stepping, exact stock open-list tie-breaking, and O(1) ZOC/river/route fast-paths.
- **Trade Strategy & City AI (`CvTradeClasses.cpp`, `CvCityStrategyAI.cpp`, `CvCityCitizens.cpp`):** Early-out `HasAnyPotentialConnection()` replacing full map-wide trade-route counting (cached across `Need`/`NoNeed` checks per city), coalesced citizen focus/specialist reallocation in `CvCityCitizens::DoTurn()`, and DB-keyed O(1) strategy dispatch tables.
- **Homeland, Tactical, Danger & Site AI (`CvHomelandAI.cpp`, `CvTacticalAI.cpp`, `CvTacticalAnalysisMap.cpp`, `CvDangerPlots.cpp`, `CvEconomicAI.cpp`, `CvCityConnections.cpp`):** Contiguous L1-resident enemy unit arrays, O(Routes×Len) trade-plunder bitmaps, hoisted invariant `canSeePlot()` checks in `ScoreExplorePlot()`, O(1) exhausted-open-list pruning in `ExecuteExplorerMoves()`, skipping redundant second explorer passes when pass 1 takes zero actions, and DB-keyed O(1) info/flavor caches.

---

## Building & Reproducing Verification From Source

1. Install **Sid Meier's Civilization V SDK** (`AppID 16830`) from Steam Tools.
2. Install **Microsoft Visual C++ Compiler for Python 2.7 (`VC9` / MSVC 2008)**.
3. Copy `CvGameCoreDLL_Expansion2` from the Steam SDK and apply [`patches/vanilla_bnw_103279_wave31_verified.patch`](patches/vanilla_bnw_103279_wave31_verified.patch).
4. Compile in ~6 seconds:
   ```powershell
   python scripts/build_vc9.py --proj-dir path\to\patched\CvGameCoreDLL_Expansion2 --out-dir build_out
   ```
5. Verify turn-by-turn determinism against your own Steam Stock `1.0.3.279` logs:
   ```powershell
   python tests/verify_determinism.py --baseline stock_Lua.log --candidate opt_Lua.log --max-turn 200
   ```

## Legal & Compatibility Notes

- Requires a legitimate copy of **Sid Meier's Civilization V: Brave New World (`v1.0.3.279`)**.
- Contains only original source diffs (`patches/`), installer/build/verification scripts, and the compiled `CvGameCore_Expansion2.dll` built from Firaxis's public Civilization V SDK.
- **Windows 11 Smart App Control:** If Smart App Control is set to `On`, Windows may block unsigned community DLLs; run `Uninstall.bat` to restore stock immediately if Civ V fails to start.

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
