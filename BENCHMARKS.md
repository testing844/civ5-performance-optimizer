# Benchmarks & 27-Wave Optimization Log

## Test System & Methodology

- **CPU:** AMD Ryzen AI 9 HX 475 (4× Zen 5 P-cores `LP 0–7`, 8× Zen 5c E-cores `LP 8–23`)
- **GPU / RAM / OS:** AMD Radeon 890M, 32 GB RAM, Windows 11
- **Game:** Official Steam *Sid Meier's Civilization V: Brave New World* (AppID `8930`), Vanilla BNW ruleset (`CvGameCore_Expansion2.dll`), Quick Combat & Quick Movement enabled in live benchmarks
- **Toolchain:** LLVM/Clang 20.1.8 (`clang-cl -m32 -march=znver5 -mno-avx512f -flto`, `lld-link`) targeting exact 32-bit VC9 ABI (`MSVCR90.dll` / `MSVCP90.dll`)
- **Telemetry Sources:**
  1. External thread-level CPU & wall-time profiler (`data/turn_profile_summary.csv`, 196 turns, T19–T192)
  2. In-DLL per-turn breakdown logger (`zen5_turn_breakdown.log`: wall ms, GameCore ms, callbacks `cb`, slices, break reasons, top 3 slowest players)
  3. Standalone deterministic 6-kernel benchmark (`bench/cv5_bench.cpp` + `data/ga_results.json`, 64-bit FNV-1a checksum `0xd4b075272378f558`)

---

## 1. Live Campaign Turn-Time Progression (196 Turns, T19–T192)

| Phase / Wave | Turns Measured | Wall Time (Clean Turns) | GameCore CPU / Turn | Key Finding |
| :--- | :---: | :---: | :---: | :--- |
| **Stock Vanilla BNW** | T19–T130 (`n=115`) | 3.13–6.58s (median **4.64s**; late T120–130 **5.44–6.58s**) | 484–859 ms | ~80% of turn wait is frame-paced inter-slice sleep |
| **+ LuaJIT 2.1 + DXVK + INI + P-Core Pin** | T131–T141 (`n=13`) | 3.24–6.88s (median 6.88s as map grew) | 781–859 ms | Smoother UI/DXVK; DLL still sleeping 1 slice/frame |
| **Wave 8 (Clang 20 Zen 5 Full-LTO + Zero-Sleep AI Batching)** | T159–T167 | **0.562–0.672s** (T167 record **0.562s**) | 328–469 ms | **~9–10× faster**; GameCore utilization jumped from ~15% → **70%+** |
| **Wave 10.1 (Waves 9–10.1: DangerPlots, TacticalMap, Trade A\* Pre-Reject, 256-slice cap, LeaderHead crash guard)** | T158–T176 | **0.547s** (T161 record; T158 core `-26.4%` vs Wave 8) | **312–375 ms** | All 23 AI civs finish in a single `cb=1` zero-sleep batch; exposed 3–15s human automove wait |
| **Wave 17 (Waves 11–17: Human Automove Batching, Trade Bitmap, Unit/City/Plot/Settler/Connections overhaul)** | T177–T192 | **0.438s** (T179 record; clean endgame T179–184 **0.438–0.656s**) | **234.4 ms** (T179) | **~13× faster than stock**; human `P0` automove dropped **3,000–15,100 ms → 31–47 ms**; exposed wartime `P36` 906ms A\* spike |
| **Waves 18–27 (Final Patch Set)** | Build & ABI Verified | Targets the wartime `P36` 906ms / `P3` 375ms A\* spikes + 100+ hot AI lookups | Exact 10/10 VC9 ABI, `DllGetGameContext` verified | Cumulative 27-wave patch in `patches/vanilla_bnw_zen5_waves1_27.patch` |

---

## 2. Genetic Algorithm Compiler & Kernel Benchmark (`cv5_bench.cpp`)

Using `bench/ga_engine_optimizer.py` (71 unique evaluations across 15 LLVM 20.1.8 + engine genes on a 128×80 = 10,240-plot Huge hex fixture with mandatory bit-exact checksum `0xd4b075272378f558`):

| Metric | Baseline (`-flto`, default thresholds) | GA Winner (`-inline-threshold=600`, `-inlinehint-threshold=750`, `-unroll-threshold=600`, `plot_prefetch_dist=4`, `astar_open_reserve=1024`) | Gain |
| :--- | :---: | :---: | :---: |
| **Total 6-Kernel Time** | 11.487 ms | **10.510 ms** | **-8.51%** |
| **Weighted Turn Time** | 3.486 ms | **3.361 ms** | **-3.59%** |
| **K1: A\* Pathfinding** | 8.739 ms | **7.678 ms** | **-12.14%** |
| **K6: Player/Empire Scan** | 0.114 ms | **0.101 ms** | **-11.40%** |
| **64-bit Checksum** | `d4b075272378f558` | `d4b075272378f558` | **Bit-Exact** |

---

## 3. Complete Wave-by-Wave Engineering Summary (Waves 1–27)

### Foundation & System Waves (Waves 1–8)
- **Waves 1–4 (Platform, INI, DXVK, LuaJIT 2.1, P-Core Affinity):** Eliminated VSync frame throttling (`WaitForVSync=0`), capped `MaxSimultaneousThreads=4`, isolated `CvGameCore` onto Zen 5 P-cores (`LP 0–7`), added optional DXVK Vulkan translation and LuaJIT 2.1 drop-in.
- **Waves 5–7 (Toolchain & GA Benchmark):** Built Clang/LLVM 20.1.8 (`-march=znver5 -mno-avx512f -mstackrealign -flto`) pipeline producing exact 32-bit VC9 ABI imports; evolved GA compiler thresholds (`inline=600 / inlinehint=750 / unroll=600`) and `+4` plot prefetch distance via `cv5_bench.cpp`.
- **Wave 8 (Single-Player Zero-Sleep AI Turn Batching in `CvGame.cpp`):** Replaced 1-slice-per-frame idle sleep during AI turns with bounded zero-sleep batching (immediately yielding on human turn, diplomacy popups, combat animations, blocking UI, or frame budget). Cut clean turn wall time from **~5.4s → 0.562s**.

### Algorithmic Overhaul Waves (Waves 9–17)
- **Wave 9 (`CvDangerPlots`, `CvTacticalAnalysisMap`):** `memset` clears, hoisted per-player diplomatic approach modifiers out of 338× inner loops, contiguous L1-resident `EnemyUnitQuick` cache in `MarkCellsNearEnemy()`, hoisted friendly/enemy unit collection in `CalculateMilitaryStrengths()`, `O(U)` `headUnitNode()` replacing `O(U²)` `getUnitByIndex()`.
- **Wave 10 (`CvTradeClasses`, `CvBuilderTaskingAI`, `CvHomelandAI`):** Exact mathematical lower-bound & landmass pre-rejection before Trade Route A* (`TradeRouteWaterPathCost >= 100/hex`, `TradeRouteLandPathCost >= 50/hex`, same-area land invariant); DB-keyed `O(1)` `GetBuildTypeFromImprovement()` table; cheap checks ahead of `AI_plotTargetMissionAIs()`.
- **Wave 10.1 (`CvGame.cpp` + `GraphicsSettingsDX11.ini`):** Raised batch slice cap `64 → 256`, added lightweight 1-line/turn telemetry logger (`zen5_turn_breakdown.log`), and set `LeaderTextureBackgroundLoad=0` to prevent stock `FJobManager` worker crashes during 3D diplomacy popups.
- **Wave 11 (`CvTacticalAI`, `CvTradeClasses`, `CvPlayer`):** Replaced `O(Plots × TradeRoutes × RouteLen)` per-plot heap-allocating trade scans in `FindTacticalTargets()` with a single-pass `O(1)` lazy byte bitmap; removed mathematically dead `PlotAlreadyTargeted()` & `IsInEnemyDominatedZone()` calls; hoisted `ProcessDominanceZones()` move-type enum outside the zone loop.
- **Wave 12 (`CvGame.cpp` Human End-Turn Automove Batching):** Extended zero-sleep batching to non-combat human end-turn automoves under Quick Movement, eliminating **3–15s** late-game human worker/move pacing delays (`P0` dropped to **31–47 ms**).
- **Wave 13 (`CvUnit`, `CvCityCitizens`):** Deduplicated `getPlotCity()` (6× → 1×) and `O(U²)` loops in `canMoveInto()`; own-territory fast path in `canEnterTerritory()`; DB-keyed ~15-entry specialist-building list in `GetAIBestSpecialistBuilding()` (replacing ~150-building scans).
- **Wave 14 (`CvEconomicAI`, `CvMilitaryAI`, `CvReligionClasses`, `CvPlayer`):** Exact 6-neighbor `plotDirection` fast path in `ScoreExplorePlot()`, `!isRevealed` pre-filter in `DoReconState()`, `headUnitNode() != NULL` guard in `ScanForBarbarians()`, `isWithinTeamCityRadius` pre-filter in `ScoreBelief()`.
- **Wave 15 (`CvMinorCivAI`, `CvPlayer`, `CvMap`):** `DoIntrusion()` iterates owned `GetPlots()` (~12 tiles) instead of all 4,160+ map plots (**~350× fewer iterations**); per-turn cached Natural Wonder happiness plot list (**~1,500× faster**); `doUpdateBarbarianCampVisibility()` + `CvMap::doTurn()` prefetching.
- **Wave 16 (`CvPlayerAI`, `CvSiteEvaluationClasses`, `CvCityConnections`, `CvHomelandAI`, `CvDiplomacyAI`, `CvTeam`, `CvBarbarians`):** ~90% inline skip + DB-cached 4× unique improvement lookups + `hexDistance` pre-filter in Settler site evaluation; `O(C)` city index array + `MOVE_ANY_ROUTE`-first land A* in `CvCityConnections`; dead loop removal in `CvDiplomacyAI`.
- **Wave 17 (`CvPlot`, `CvUnit`, `CvCity`, `CvPlayer`, `CvAIOperation`):** Empty-plot exit in `verifyUnitValidPlot()`; 4×→1× religion/info resolution in `calculateNatureYield()`; eliminated 6×/hex `UNITCLASS_MISSIONARY` string lookups in `CvUnit::setXY()`; DB-cached `IsGreatPerson()` & `AI_promotionValue()`; skipped discarded AI notifications & LOS scans in `CvCity::DoNearbyEnemy()`. **Live record: `0.438s` wall / `234.4 ms` GameCore on T179.**

### Wartime A\* & Deep AI Subsystem Waves (Waves 18–27)
- **Wave 18 (`CvAStar`, `CvGame`):** Replaced Vanilla BNW's `O(N)` doubly-linked `CvAStar` open list with an **`O(log N)` intrusive binary min-heap** (`m_openHeap`, `m_closedNodes`, `m_iHeapIndex`, deterministic LIFO `m_uiOpenSeq` tie-breaker); contiguous 64B-aligned 1D node pools for `CvAStar` and `CvTwoLayerPathFinder`; branchless `xRange`/`yRange`/`isValid`; raised batch UI budget `600ms → 1200ms`.
- **Wave 19 (`CvAStar`, `CvUnit`, `CvGameCoreUtils`):** Added exact **`m_iMaxTurns` horizon pruning** (`CvAStar::Step()` + RAII guard in `GeneratePath()`) to `CanReachInXTurns()` + `movesLeft() <= 0` fast-reject (bounds unreachable 1-turn wartime flood-fills from ~4,160 plots → ~15 plots, directly targeting the `P36` 906ms wartime spike); hoisted cheap `DOMAIN_LAND->water` and foreign-occupied checks ahead of parent-chain walks in `PathValid()` and `TacticalAnalysisMapPathValid()`.
- **Wave 20 (`CvTacticalAI`, `CvHomelandAI`, `CvUnit`):** Added optional `iMaxTurnsBound` to `TurnsToReachTarget()` and bounded all `<= 1` / `== 0` callers across `CvTacticalAI` (`FindUnitsWithinStrikingDistance`, `ExecuteAttack`, `ExecuteEscortEmbarkedMoves`, `PlotSingleHexOperationMoves`, `PlotNavalEscortOperationMoves`, `ExecuteBarbarianCivilianEscortMove`) and `CvHomelandAI` (`ExecuteSSPartAdds`).
- **Wave 21 (`CvUnit` Combat Strength Overhaul):** DB-keyed `O(1)` per-`UnitType` required strategic-resource cache in `GetStrategicResourceCombatPenalty()` (skips 45-resource loop on ~75% of units); gated `IsFriendlyUnitAdjacent()` behind `GetAdjacentModifier() != 0` (~99% skip); gated `IsNearGreatGeneral()` behind `!IsIgnoreGreatGeneralBenefit()`; deferred `GetFounderBenefitsReligion()` into `if (pBattlePlot != NULL)`; added owner/atWar pre-filters before `::getUnit()` in 5 adjacent-unit scans.
- **Wave 22 (`CvPlot`):** Own-unit skips before `GetPlayerUnit()` + cheap `IsCanDefend()`/`isEnemy()`/`isOtherTeam()` ahead of `isInvisible()` across 6 hot defender/enemy visibility scans; hex-space hoisted 6-neighbor scans in `isAdjacentPlayer`, `isAdjacentTeam`, `GetNumAdjacentDifferentTeam`.
- **Wave 23 (`CvReligionClasses`, `CvCity`, `CvCityStrategyAI`):** `NO_RELIGION` fast exit in `GetReligion()`; guarded `GetNumReligionsWithFollowers()` behind `GetYieldPerReligionTimes100() != 0`; replaced 44-branch heap `CvString` + `strcmp` chain in `CvCityStrategyAI::DoTurn()` with a DB-keyed `O(1)` `switch` jump table.
- **Wave 24 (`CvMilitaryAI`, `CvEconomicAI`):** Replaced 25-way `CvMilitaryAI` and 40-way `CvEconomicAI` `CvString` + `strcmp` strategy dispatch chains with DB-keyed `O(1)` `switch` jump tables; added `O(1)` landmass area-size pre-check in `IsTestStrategy_IslandStart()`.
- **Wave 25 (`CvPlayer`):** `+4` prefetch in `updateYield()`; stack-cached target city `(x, y)` coordinates in `DoUpdateProximityToPlayer()` (eliminating `O(M*N)` city linked-list chasing); `O(R)` resource-reveal pre-check in `processPolicies()` skipping full-map scans on ~99% of policy adoptions.
- **Wave 26 (`CvGrandStrategyAI`, `CvCultureClasses`, `CvMinorCivAI`):** DB-keyed `O(1)` caches eliminating 12 lookups in `CvGrandStrategyAI`, 25 Great Work/Guild/Victory lookups in `CvCultureClasses`, and 22 repeated `ERA_*` lookups in `CvMinorCivAI` (called on every Food/Culture/Faith city yield refresh); precomputed `abMetMajor[MAX_PLAYERS]` bitmask + `+4` prefetch in `GetConquestPriority()`.
- **Wave 27 (`CvHomelandAI`, `CvUnit`, `CvMilitaryAI`):** DB-keyed `O(1)` caches eliminating 11 `GC.getFlavorTypes()` string-compare loops per AI turn in `CvHomelandAI` and 26 strategy/flavor `getInfoTypeForString()` calls in `CvMilitaryAI`; replaced remaining `O(U²)` `getUnitByIndex()` scans in `CvUnit.cpp` (`canHeal` defender check & `repairFleet`) with `O(U)` `headUnitNode()` walks.
