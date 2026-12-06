# Benchmarks & Determinism Audit (`v1.1.0` — Wave 31)

All measurements below compare untouched **Steam Stock `1.0.3.279`** (`CvGameCore_Expansion2.dll`, SHA-256 `EE97E23B0B9502451881511A13FD3FF6FD8800BCC6CB0BAB9AE4C08A6C0403A3`) against **Wave 31 (`v1.1.0`)** (`CvGameCore_Expansion2.dll`, SHA-256 `17E1E2B706523DFF2FBAAF528AAE7251BB2D1AEAF19629875F7FDD308766050E`), built from the official Steam Civilization V SDK (`1.0.3.279`) with native MSVC 2008 (`/fp:strict`).

## 1. Multi-Turn Determinism & Speedup Summary

Every run uses read-only `TurnProcessing.lua` `DETCHECK` snapshots logged at the start of every turn for all 25 alive/ever-alive players (major civs, city-states, and barbarians): score, gold, science, culture, faith, excess happiness, current tech, sorted city list `(x, y, pop, production_id, progress, damage)`, and sorted unit list `(type, x, y, damage, xp)`.

| Scenario | Turns | Snapshots | Steam Stock `1.0.3.279` | Wave 31 (`v1.1.0`) | Speedup | Diffs |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Control (Stock Run 1 vs Stock Run 2)** | `T177 → T187` | `275` | `78.83s` | `78.83s` | `1.00×` | **`0 / 275`** |
| **Early Game (from Turn 0)** | `T0 → T50` | `1,275` | `304.62s` (`6.09s/turn`) | `43.50s` (`0.87s/turn`) | **`7.00×`** | **`0 / 1,275`** |
| **Full 200-Turn Campaign (from Turn 0)** | `T0 → T200` | `5,025` | `2,169.78s` (`10.85s/turn`) | `784.81s` (`3.92s/turn`) | **`2.76×`** | **`0 / 5,025`** |
| **Late-Game Wartime (Quick Combat/Move ON)** | `T177 → T187` | `275` | `78.83s` (`7.88s/turn`) | `25.44s` (`2.54s/turn`) | **`3.10×`** | **`0 / 275`** |

> Note: The Turn 0 → Turn 200 save has unit movement/combat animations **ON**, so later turns include EXE 3D animation wait time (`hasBusyUnitOrCity`) that cannot be skipped without enabling Quick Combat / Quick Movement. On the late-game wartime save with Quick Combat & Quick Movement **ON**, pure AI/DLL turn time drops from **`7.88s/turn` to `2.54s/turn` (`3.10×`)**.

## 2. Progression Across Waves (Late-Game Wartime `T177 → T187`)

| Build | Compiler | Base SDK | `T177 → T187` Time | Speedup vs Stock | Diffs vs Stock `1.0.3.279` |
| --- | --- | --- | :---: | :---: | :---: |
| Steam Stock `1.0.3.279` | VC9 `/fp:strict` | `1.0.3.279` | `78.83s` (`7.88s/t`) | `1.00×` | `0 / 275` |
| Wave 27 aligned (`vc9_opt_279`, Bugs #1–#4 fixed) | VC9 `/fp:strict` | `1.0.3.279` | `33.95s` (`3.40s/t`) | `2.32×` | `0 / 275` |
| Waves 28–30 (`HasAnyPotentialConnection`, Explorer, Coalesced Citizens, 3s batch) | VC9 `/fp:strict` | `1.0.3.279` | `29.11s` (`2.91s/t`) | `2.71×` | `0 / 275` |
| **Wave 31 (`v1.1.0`, + Explorer double-pass skip)** | **VC9 `/fp:strict`** | **`1.0.3.279`** | **`25.44s` (`2.54s/t`)** | **`3.10×`** | **`0 / 275` (`0 / 5,300` total)** |

## 3. Root-Cause Audit of Determinism Divergences Eliminated in `v1.1.0`

During systematic binary-search determinism testing against Steam Stock `1.0.3.279`, we found and fixed **four** subtle gameplay divergences (plus two toolchain/SDK parity mismatches) that existed in `v1.0.0`:

1. **SDK Version Mismatch (`1.0.3.144` vs `1.0.3.279`):** `v1.0.0` was patched against the older 2014 `1.0.3.144` GitHub SDK rather than Steam's official `1.0.3.279` SDK (`AppID 16830`), missing Firaxis's `1.0.3.276/279` balance/AI fixes (e.g. `CvEraInfo::getWarmongerPercent()`). **Fix:** Rebased cleanly onto official Steam `1.0.3.279` SDK.
2. **Clang SSE2 vs VC9 x87 `/fp:strict` Floating-Point Parity:** Even *unpatched* `1.0.3.279` compiled with Clang 20 (`-march=x86-64-v3`, SSE2 64-bit FP) diverged from Steam Stock on Turn 178 (`P0` Culture `703 → 733`, 3 city build picks), whereas native MSVC 2008 `/fp:strict` (80-bit x87 intermediate precision) matched Steam Stock with `0` diffs. **Fix:** Build with native VC9 `/fp:strict`.
3. **Bug #1 (`CvAStar.cpp`, Waves 18–19):** (a) Binary min-heap open list broke equal-`m_iTotalCost` ties pure-LIFO instead of stock `AddToOpen`'s head-LIFO / tail-FIFO order; (b) `CanReachInXTurns` returned `0` turns for `pTarget == pUnit->plot()` even when `movesLeft() == 0`. **Fix:** Restored exact stock linked-list open queue while keeping 1D aligned node pools & `m_closedNodes` vector, and guarded `pUnit->movesLeft() > 0`.
4. **Bug #2 (`CvUnitMovement.cpp`, Wave 13 `CheckAdjPlotZOC`):** `if (eNodeOwner == eUnitOwner)` skipped Barbarians exerting ZOC on other Barbarians (which stock allows via `unit_loop_team_type == BARBARIAN_TEAM`), diverging a Barbarian Galley on Turn 20. **Fix:** Guarded `eUnitOwner != BARBARIAN_PLAYER`.
5. **Bug #3 (`CvGame.cpp`, Wave 8 batch loop):** Batching across AI turns without returning to the EXE delayed asynchronous `gDLL->send*` messages (`DoMinorBullyGold`, `DoMinorBullyUnit`, `DoMinorPledgeProtection`, `DoMinorBuyout`, `DoMinorGiftGold`, `DoMinorGiftTileImprovement`, `SendFaithPurchase`, `sendLaunch`, `sendNetDealAccepted`, `sendNetDemandAccepted`) past their original turn slice — caught at Turn 23 (`P4` missing +65 Gold City-State tribute). **Fix:** Added `CvGame::NotifyPendingExeMessage()` / `ConsumePendingExeMessage()` to yield back to the EXE immediately on any queued message (~0ms average overhead; fires <1 time per 10 turns in late game).
6. **Bug #4 (`CvAStar.cpp`, Wave 19 `m_iMaxTurns` pruning):** Skipping `CreateChildren()` on nodes at the `m_iMaxTurns` boundary marked them `CLOSED` with `0` children; if a cheaper/higher-moves path later reached the same tile (`UpdateParents`), it could never expand past it — caught at Turn 83 (`P4` Scout moving `(24,22) → (24,24)` instead of `(22,22)`). **Fix:** Removed `m_iMaxTurns` pruning (which also restored full `bReuse` path caching across calls and improved speed).
