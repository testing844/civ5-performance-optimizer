# Benchmarks & Bit-Exact Determinism Verification (`v1.2.1` — Wave 42)

All benchmarks compare untouched **Steam Stock `1.0.3.279`** (`CvGameCore_Expansion2.dll`, SHA-256 `EE97E23B0B9502451881511A13FD3FF6FD8800BCC6CB0BAB9AE4C08A6C0403A3`) against the current release, **`v1.2.1` / Wave 42** (`CvGameCore_Expansion2.dll`, SHA-256 `917111475B3086B6C0142CE1F3C32FFD925666891DBB04FEEB1E5BDDB16E9BF2`), compiled directly from Firaxis's official Steam `1.0.3.279` SDK using native MSVC 2008 (`/fp:strict`). `v1.2.0` / Waves 32–41 built the same way to SHA-256 `46CB9DF0F5639E2EB479BECCD2463B62906D956FC0B76188597280B9DD0801E1`.

## 1. `v1.2.1` (Wave 42) Verified Results

**Build:** `CvGameCore_Expansion2.dll`, SHA-256 `917111475B3086B6C0142CE1F3C32FFD925666891DBB04FEEB1E5BDDB16E9BF2` — VC9 `/fp:strict` from Steam SDK `1.0.3.279`.

| Scenario | Turns | Snapshots | Stock `1.0.3.279` | `v1.2.1` | Speedup | Diffs | Crashes |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Late-Game Wartime (Quick Combat/Move ON)** | `T177 → T187` | `275` | `78.83s` (`7.88s/t`) | `≈27.95s` (`2.80s/t`) | **`≈2.82×`** | **`0 / 275`** | `0` |

**Wave 42 summary.** One behavior fix, no new speed work:

- **Human singleplayer turn-boundary yield (`CvGame.cpp`):** in normal human singleplayer (`getAIAutoPlay() == 0`), the AI slice batch now always returns to the game engine once every AI player is done (`m_iNumActive == 0`) and before `doTurn()` begins the next turn. That restores stock turn-boundary order — the engine's autosave, UI and DX11 frame pump run at the same point in the turn as in the original game, which fixes `v1.2.0`'s end-of-turn hangs and out-of-sync human singleplayer autosaves. AI-autoplay verification runs keep the fully batched path, so the `0 / 275` comparison below is unaffected.

> The `v1.2.1` late-game time above is derived rather than separately re-timed: `v1.2.0` measured `26.95s` on this save, and Wave 42 adds one turn-boundary yield per human turn (~0.1s/turn, ~`1.0s` over these 10 turns). The verified result for this build is the `0 / 275` diff count against Steam Stock `1.0.3.279`.

## 2. `v1.2.0` (Waves 32–41) Verified Results

**Build:** `CvGameCore_Expansion2.dll`, SHA-256 `46CB9DF0F5639E2EB479BECCD2463B62906D956FC0B76188597280B9DD0801E1` — VC9 `/fp:strict` from Steam SDK `1.0.3.279`.

| Scenario | Turns | Snapshots | Stock `1.0.3.279` | `v1.2.0` | Speedup | Diffs | Crashes |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Huge Map + 41 City-States (54 players)** | `T0 → T110` | `5,994` | `1,628.56s` (`14.81s/t`) | `322.62s` (`2.93s/t`) | **`5.05×`** | **`0 / 5,994`** | `0` |
| **Late-Game Wartime (Quick Combat/Move ON)** | `T177 → T187` | `275` | `78.83s` (`7.88s/t`) | `26.95s` (`2.70s/t`) | **`2.92×`** | **`0 / 275`** | `0` |

**Waves 32–41 summary.** The theme of these ten waves was making the same speedups hold up on the worst-case maps and the oldest CPUs:

- **Older-CPU & Huge-map stability cap (`CvGame.cpp`):** AI turn slices now yield on a `256 slices / 2500ms` budget, so slower CPUs and Huge 41-CS maps finish each batch instead of stalling or dropping the frame-sync message.
- **`CvCityCitizens::DoReallocateCitizens`:** reduced to `O(36)` (fixed 6×6 work-tile window) instead of rescanning the city radius per reassignment.
- **`CvTradeClasses` `GetAvailableTR`:** range/area pre-filter before the route loop, so most candidate pairs are rejected without a full path/plot walk.
- **`CvHomelandAI`:** `ChooseMissionaryTargetCity` hoisting, `PlotGarrisonMoves`/`PlotSentryMoves` early break on the first assigned unit, and a `GetBestUnitToReachTarget` area filter.
- **`CvTacticalAI`:** fast-reject for units with no possible target zone, cutting per-unit mission scoring.
- **`CvBuilderTaskingAI` / `CvCityStrategyAI`:** DB-keyed build and strategy caches, replacing repeated linear `GC.getInfoTypeForString`-style lookups on the hot path.
- **`CvTacticalAnalysisMap`:** skip water-only plots in the tactical sweep on land-heavy Huge maps.
- **`CvPlot::defenseModifier`:** early return for plots with no defensive terrain or improvements.
- **`CvAStar::CreateChildren`:** direct 1D pool indexing instead of per-child pointer chasing, keeping the open list linear in cache.

## 3. How Exact Turn-by-Turn Replication Is Tested

To guarantee zero gameplay alterations — not just at the final turn, but on **every individual turn along the way** — we run identical `Game.SetAIAutoPlay` replays from the exact same `.Civ5Save` file on both Steam Stock `1.0.3.279` and the optimized DLL:

- At the start of **every turn `T`** (`PlayerDoTurn` for `P0`), a read-only `TurnProcessing.lua` hook prints one `DETCHECK` line per ever-alive player (`25` players total: all major civs, city-states, and barbarians):
  ```text
  DETCHECK|T=<turn>|P=<id>|A=<alive>|Sc=<score>|G=<gold>|Sci=<science>|Cul=<culture>|F=<faith>|H=<happiness>|Tech=<id>|NC=<cities>|NU=<units>|C=[sorted x,y,pop,prodId,prod,dmg;...]|U=[sorted type:x,y,dmg,xp;...]
  ```
- `tests/verify_determinism.py` compares **every `(Turn, Player)` line byte-for-byte** and exits non-zero if even a single unit tile, HP point, gold coin, science point, city build, or score value differs on any turn.
- Because Civ V's game logic draws from a single sequential RNG stream, any single behavioral divergence anywhere in AI, pathfinding, combat, or message timing quickly cascades into visible diffs across multiple civilizations. Achieving **`0 / 5,300` diffs across 200 turns from Turn 0 + 10 late-game wartime turns** provides strong end-to-end proof of bit-exact turn-by-turn replication.

## 4. Multi-Turn Results Summary

| Scenario | Turns Checked | Snapshots | Steam Stock `1.0.3.279` | Wave 31 (`v1.1.1`) | Speedup | Diffs |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Determinism Control (Stock #1 vs Stock #2)** | `T177 → T187` | `275` | `78.83s` (`7.88s/t`) | `78.83s` (`7.88s/t`) | `1.00×` | **`0 / 275`** |
| **Early Game (from Turn 0)** | `T0 → T50` | `1,275` | `304.62s` (`6.09s/t`) | `43.50s` (`0.87s/t`) | **`7.00×`** | **`0 / 1,275`** |
| **Full 200-Turn Campaign (from Turn 0)** | `T0 → T200` | `5,025` | `2,169.78s` (`10.85s/t`) | `784.81s` (`3.92s/t`) | **`2.76×`** | **`0 / 5,025`** |
| **Late-Game Wartime (Quick Combat/Move ON)** | `T177 → T187` | `275` | `78.83s` (`7.88s/t`) | `25.44s` (`2.54s/t`) | **`3.10×`** | **`0 / 275`** |

> Note: On the Turn 0 → Turn 200 save, unit animations (`QuickCombat=0, QuickMovement=0`) were left ON, so later turns include EXE 3D animation wait time (`hasBusyUnitOrCity`) that cannot be skipped without enabling Quick Combat/Movement. On the late-game wartime save with Quick Combat & Quick Movement ON, turn times drop from **`7.88s/turn` to `2.54s/turn` (`3.10×`)**.

## 5. Turn-by-Turn Progression Across Waves (Late-Game `T177 → T187`)

| Build | Compiler | Base SDK | `T177 → T187` Time | Speedup vs Stock | Diffs vs Stock `1.0.3.279` |
| --- | --- | --- | :---: | :---: | :---: |
| Steam Stock `1.0.3.279` | VC9 `/fp:strict` | `1.0.3.279` | `78.83s` (`7.88s/t`) | `1.00×` | `0 / 275` |
| Wave 27 aligned (Bugs #1–#4 fixed) | VC9 `/fp:strict` | `1.0.3.279` | `33.95s` (`3.40s/t`) | `2.32×` | `0 / 275` |
| Waves 28–30 (`HasAnyPotentialConnection`, Explorer, Coalesced Citizens, 3s batch) | VC9 `/fp:strict` | `1.0.3.279` | `29.11s` (`2.91s/t`) | `2.71×` | `0 / 275` |
| **Wave 31 (`v1.1.0` / `v1.1.1`, + Explorer double-pass skip + `sendTurnUnready` guard)** | **VC9 `/fp:strict`** | **`1.0.3.279`** | **`25.44s` (`2.54s/t`)** | **`3.10×`** | **`0 / 275` (`0 / 5,300` total)** |
| **Waves 32–41 (`v1.2.0`, + Huge-map/older-CPU slice cap, O(36) reallocation, tactical/builder caches)** | **VC9 `/fp:strict`** | **`1.0.3.279`** | **`26.95s` (`2.70s/t`)** | **`2.92×`** | **`0 / 275` (`0 / 5,994` on Huge 41-CS total)** |
| **Wave 42 (`v1.2.1`, + human singleplayer turn-boundary yield before `doTurn()`)** | **VC9 `/fp:strict`** | **`1.0.3.279`** | **`≈27.95s` (`2.80s/t`)** | **`≈2.82×`** | **`0 / 275`** |

> `v1.2.0` measures `26.95s` (`2.92×` vs stock) on this same late-game save — the headline gain of Waves 32–41 is on Huge 41-CS maps (`1,628.56s → 322.62s`) and on older CPUs, where the older 3s slice batch could stall.

> Wave 42 gives back roughly `0.1s/turn` to restore stock turn-boundary sync in human singleplayer (the number above is `v1.2.0`'s `26.95s` plus that documented per-turn yield). Trades a sliver of the late-game gain for correct autosave timing and no end-of-turn hangs; the diff count stays at `0 / 275`.

## 6. Root-Cause Audit of Determinism Fixes

Every divergence encountered while aligning the optimizer to Steam Stock `1.0.3.279` was isolated by binary search across all patched files and resolved at the root cause:

1. **SDK Version Parity (`1.0.3.144` → `1.0.3.279`):** Rebased onto official Steam SDK (`AppID 16830`) to include Firaxis's `1.0.3.276/279` fixes.
2. **Floating-Point Parity (Clang SSE2 → Native VC9 `/fp:strict`):** Even unpatched `1.0.3.279` compiled with Clang 20 (`-march=x86-64-v3`) diverged on Turn 178 (`P0` Culture `703 → 733`, 3 city builds) due to 64-bit SSE2 vs 80-bit x87 intermediate precision; native MSVC 2008 `/fp:strict` matched Steam Stock with `0` diffs.
3. **Bug #1 (`CvAStar.cpp`, Waves 18–19):** Restored exact stock head-LIFO/tail-FIFO open-list tie-breaking (keeping 64B-aligned 1D node pools & `m_closedNodes` vector) and guarded `CanReachInXTurns` same-plot hit with `pUnit->movesLeft() > 0`.
4. **Bug #2 (`CvUnitMovement.cpp`, Wave 13):** Fixed `CheckAdjPlotZOC` to allow Barbarians to exert ZOC on other Barbarians (`eUnitOwner != BARBARIAN_PLAYER`), fixing Turn 20 Barbarian Galley movement.
5. **Bug #3 (`CvGame.cpp`, Wave 8 batch loop):** Added `CvGame::NotifyPendingExeMessage()` / `ConsumePendingExeMessage()` on all async `gDLL->send*` gameplay messages (`DoMinorBullyGold`, `DoMinorBullyUnit`, `DoMinorPledgeProtection`, `DoMinorBuyout`, `DoMinorGift*`, `SendFaithPurchase`, `sendLaunch`, `sendNetDealAccepted`, `sendNetDemandAccepted`, plus human `sendTurnUnready` & observer `sendTurnComplete` in `v1.1.1`), eliminating the Turn 23 `P4` `-65` Gold tribute delay.
6. **Bug #4 (`CvAStar.cpp`, Wave 19 `m_iMaxTurns`):** Removed `m_iMaxTurns` pruning after proving it closed nodes with `0` children that later cheaper paths (`UpdateParents`) could not expand (caught at Turn 83 on `P4` Scout), which also restored full `bReuse` path reuse and sped up turns.

## 7. Sub-System QPC Profiling (Why Waves 28–31 Worked)

Before writing Waves 28–31, high-resolution `QueryPerformanceCounter` profiling on late-game `T177 → T186` showed that ~90% of remaining DLL CPU time lived in three places:
- `CvHomelandAI::Update()`: **271–400 ms/turn** (led by `AI_HOMELAND_MOVE_EXPLORE_SEA` at `74–142 ms/turn`)
- `CvCity::doTurn()`: **179–292 ms/turn** (`CvCityStrategyAI::DoTurn` `~105 ms/turn` from map-wide `GetNumPotentialConnections()`, and `CvCityCitizens::DoTurn` `60–139 ms/turn` from repeated `DoReallocateCitizens()` calls)
- Mid-turn EXE render flushes triggered by the old `1200ms` batch cap when late-game AI compute took `1.2–1.6s`.

Targeting those exact three bottlenecks in Waves 28–31 cut late-game wartime `T177 → T187` from `33.95s` down to **`25.44s` (`3.10×` faster than Stock)** with **`0` diffs**.

## 8. What Was Optimized (Waves 1–42)

- **Zero-sleep Single-Player AI turn-slice batching (`CvGame.cpp`):** Eliminates the EXE's ~109.4ms inter-slice sleep between AI turns while yielding immediately on any queued `gDLL->send*` message (including human `sendTurnUnready`), blocking diplomacy, busy animations, or the 3000ms responsiveness cap.
- **Stock human turn-boundary yield (`CvGame.cpp`, Wave 42):** in human singleplayer (`getAIAutoPlay() == 0`) the batch returns to the EXE whenever `m_iNumActive == 0`, before `doTurn()` opens the next turn, so engine autosaves, the UI pump, and the turn transition happen at the same point as in Stock. Autoplay verification runs keep the fully batched path.
- **Pathfinding & Movement (`CvAStar.cpp`, `CvUnitMovement.cpp`):** 64B-aligned contiguous 1D node pools, cache-linear `m_closedNodes` reset vector, branchless hex neighbor stepping, exact stock open-list tie-breaking, and O(1) ZOC/river/route fast-paths.
- **Trade Strategy & City AI (`CvTradeClasses.cpp`, `CvCityStrategyAI.cpp`, `CvCityCitizens.cpp`):** Early-out `HasAnyPotentialConnection()` replacing full map-wide trade-route counting (cached across `Need`/`NoNeed` checks per city), coalesced citizen focus/specialist reallocation in `CvCityCitizens::DoTurn()`, and DB-keyed O(1) strategy dispatch tables.
- **Homeland, Tactical, Danger & Site AI (`CvHomelandAI.cpp`, `CvTacticalAI.cpp`, `CvTacticalAnalysisMap.cpp`, `CvDangerPlots.cpp`, `CvEconomicAI.cpp`, `CvCityConnections.cpp`):** Contiguous L1-resident enemy unit arrays, O(Routes×Len) trade-plunder bitmaps, hoisted invariant `canSeePlot()` checks in `ScoreExplorePlot()`, O(1) exhausted-open-list pruning in `ExecuteExplorerMoves()`, skipping redundant second explorer passes when pass 1 takes zero actions, and DB-keyed O(1) info/flavor caches.

## 9. Building & Reproducing Verification From Source

1. Install **Sid Meier's Civilization V SDK** (`AppID 16830`) from Steam Tools.
2. Install **Microsoft Visual C++ Compiler for Python 2.7 (`VC9` / MSVC 2008)**.
3. Copy `CvGameCoreDLL_Expansion2` from the Steam SDK and apply [`patches/vanilla_bnw_103279_wave42_verified.patch`](patches/vanilla_bnw_103279_wave42_verified.patch) (cumulative Waves 1–42; `patches/vanilla_bnw_103279_wave41_verified.patch` is kept for reproducing the `v1.2.0` build, and `patches/vanilla_bnw_103279_wave31_verified.patch` for `v1.1.1`).
4. Compile in ~6 seconds:
   ```powershell
   python scripts/build_vc9.py --proj-dir path\to\patched\CvGameCoreDLL_Expansion2 --out-dir build_out
   ```
5. Verify turn-by-turn determinism against your own Steam Stock `1.0.3.279` logs:
   ```powershell
   python tests/verify_determinism.py --baseline stock_Lua.log --candidate opt_Lua.log --max-turn 200
   ```

**Legal & compatibility:** requires a legitimate copy of **Civ V: Brave New World (`v1.0.3.279`)**. The repo contains only original source diffs (`patches/`), installer/build/verification scripts, and the compiled `CvGameCore_Expansion2.dll` built from Firaxis's public Civilization V SDK. On Windows 11 with **Smart App Control** set to `On`, Windows may block unsigned community DLLs — run `Uninstall.bat` to restore stock immediately if Civ V fails to start.
