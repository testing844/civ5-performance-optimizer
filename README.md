# Civilization V (Brave New World) Performance Optimizer

High-performance drop-in `CvGameCore_Expansion2.dll` for **Sid Meier's Civilization V: Brave New World (`v1.0.3.279`)** that accelerates AI turn processing by **2.76×–7.00×** while maintaining **100% bit-exact gameplay determinism** against Steam Stock `1.0.3.279`.

## Verified Determinism Proof (Zero Gameplay Changes)

Every optimization in **v1.1.0 (Wave 31)** was built directly from the official Steam Civilization V SDK (`1.0.3.279`) using native **MSVC 2008 (`VC9`, `/fp:strict`)** for exact x87 floating-point parity with Firaxis's stock DLL, and verified turn-by-turn against Steam Stock `1.0.3.279` using automated `Game.SetAIAutoPlay` replays capturing every player's score, gold, science, culture, faith, happiness, current research, every city's coordinates/population/production/damage, and every unit's type/coordinates/damage/XP:

| Verification Suite | Turns | Player-Turn Snapshots | Steam Stock `1.0.3.279` | Wave 31 (`v1.1.0`) | Speedup | Gameplay Diffs |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Early Game (from Turn 0)** | `T0 → T50` | `1,275` | `304.62s` (`6.09s/turn`) | `43.50s` (`0.87s/turn`) | **`7.00×`** | **`0 / 1,275`** |
| **Full 200-Turn Campaign (from Turn 0)** | `T0 → T200` | `5,025` | `2,169.78s` (`10.85s/turn`) | `784.81s` (`3.92s/turn`) | **`2.76×`** | **`0 / 5,025`** |
| **Late-Game Wartime (Quick Combat/Move ON)** | `T177 → T187` | `275` | `78.83s` (`7.88s/turn`) | `25.44s` (`2.54s/turn`) | **`3.10×`** | **`0 / 275`** |

> **Why v1.1.0 ships a single universal x86 binary:** Earlier Clang/LLVM builds used SSE2 64-bit math instead of Firaxis's x87 80-bit `/fp:strict`, which caused minor floating-point tie-break divergences on late-game city builds and culture yields. Building with native MSVC 2008 `/fp:strict` on the official `1.0.3.279` SDK achieves **0 / 5,300 diffs** AND produces one portable x86 DLL that runs on **every Windows CPU** (no AVX2 or CPU-specific ISA required).

## Quick Install

1. Download **`civ5-bnw-optimizer-v1.1.0-universal-x86.zip`** from the [Releases](https://github.com/testing844/civ5-performance-optimizer/releases) page.
2. Close Civilization V and extract the zip to any folder.
3. Double-click **`Install.bat`**:
   - Automatically locates your Steam Civilization V installation (including secondary Steam libraries).
   - Backs up your stock DLL to `CvGameCore_Expansion2.dll.stock.bak`.
   - Installs the verified `v1.1.0` `CvGameCore_Expansion2.dll` and checks its SHA-256 hash.
   - Optionally applies recommended INI optimizations (`WaitForVSync=0`, leaderhead crash guard, Quick Combat/Movement).
4. Launch Civilization V normally through Steam.

To revert at any time, double-click **`Uninstall.bat`** (or use Steam's *Verify integrity of game files*).

## What Was Optimized (Waves 1–31)

- **Zero-sleep Single-Player AI turn-slice batching (`CvGame.cpp`):** Eliminates the EXE's hardcoded `~109.4ms` inter-slice sleep between AI players while immediately yielding back to the EXE whenever any DLL call queues an asynchronous `gDLL->send*` message (City-State tribute/bullying, pledges of protection, buyouts, faith-purchase resets, spaceship launches, or human diplomacy deals) so every message dispatches on the exact same slice as Stock.
- **Pathfinding & Movement (`CvAStar.cpp`, `CvUnitMovement.cpp`):** 64B-aligned contiguous 1D node pools, cache-linear closed-node reset vector, branchless hex neighbor coordinate stepping, exact stock linked-list open-queue tie-breaking, and O(1) ZOC/river/route fast-paths.
- **Trade Strategy & City AI (`CvTradeClasses.cpp`, `CvCityStrategyAI.cpp`, `CvCityCitizens.cpp`):** Early-out `HasAnyPotentialConnection()` replacing full map-wide trade-route counting (cached across `Need`/`NoNeed` checks per city), coalesced citizen focus/specialist reallocation eliminating redundant `DoReallocateCitizens()` passes, and DB-keyed O(1) strategy dispatch tables.
- **Homeland, Tactical, Danger & Site AI (`CvHomelandAI.cpp`, `CvTacticalAI.cpp`, `CvTacticalAnalysisMap.cpp`, `CvDangerPlots.cpp`, `CvEconomicAI.cpp`, `CvCityConnections.cpp`):** Contiguous L1-resident enemy unit arrays, O(Routes×Len) trade-plunder bitmaps, hoisted invariant `canSeePlot()` checks in `ScoreExplorePlot()`, O(1) exhausted-open-list pruning in `ExecuteExplorerMoves()`, skipping redundant second explorer passes when pass 1 has zero actions, and DB-keyed O(1) info/flavor caches replacing repeated `getInfoTypeForString` lookups.

## Building From Source

1. Install **Sid Meier's Civilization V SDK** (`AppID 16830`) from Steam Tools.
2. Install **Microsoft Visual C++ Compiler for Python 2.7 (`VC9` / MSVC 2008)**.
3. Copy `CvGameCoreDLL_Expansion2` from the Steam SDK and apply [`patches/vanilla_bnw_103279_wave31_verified.patch`](patches/vanilla_bnw_103279_wave31_verified.patch).
4. Build in ~7 seconds with:
   ```powershell
   python scripts/build_vc9.py --proj-dir path\to\patched\CvGameCoreDLL_Expansion2 --out-dir build_out
   ```
5. Verify bit-exact determinism against your own Steam Stock `1.0.3.279` logs with [`tests/verify_determinism.py`](tests/verify_determinism.py).

See [`BENCHMARKS.md`](BENCHMARKS.md) for the full turn-by-turn breakdown and root-cause analysis of all 4 determinism bugs found and eliminated during verification.

## Legal & Compatibility Notes

- Requires a legitimate copy of **Sid Meier's Civilization V: Brave New World (`v1.0.3.279`)**.
- Contains only original source diffs (`patches/`), installer/build/test scripts, and the compiled `CvGameCore_Expansion2.dll` built from Firaxis's public Civilization V SDK.
- **Windows 11 Smart App Control:** If Smart App Control is enabled (`On`), Windows may block unsigned community DLLs; run `Uninstall.bat` to restore stock immediately if Civ V fails to start.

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

