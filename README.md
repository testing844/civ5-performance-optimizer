# Civilization V: Brave New World — Performance Optimizer

Makes **Civilization V: Brave New World (v1.0.3.279)** AI turns **3×–7× faster** with **zero gameplay changes**.

- **Works on Windows** (all Intel & AMD CPUs — one universal download).
- **Works on Linux & Steam Deck** (via Steam Play / Proton).
- **100% vanilla gameplay & saves:** same rules, same AI decisions, same combat, same random outcomes.

---

## Proven Identical Turn by Turn

Most performance mods assume nothing in gameplay changed. Because Civ V is deterministic, even one tiny mistake in pathfinding or timing quickly shifts battles, city builds, and unit positions within a few turns.

To be sure gameplay stays identical, we ran the exact same save file on both the **original Steam game** and this **optimizer** and checked **every civilization, city-state, and barbarian on every single turn**:
- Score, gold, science, culture, faith, happiness, and current tech
- Every city's location, population, current build, progress, and HP
- Every unit's type, tile position, HP, and XP

| Test | Turns Checked | Original Steam Game | Optimizer (`v1.2.1`) | Speedup | Gameplay Differences |
| --- | :---: | :---: | :---: | :---: | :---: |
| **Early Game (from Turn 0)** | `0 → 50` | `6.1s / turn` | `0.9s / turn` | **`7.0×`** | **`0 / 1,275` checks** |
| **Full 200-Turn Game (from Turn 0)** | `0 → 200` | `10.9s / turn` | `3.9s / turn` | **`2.8×`** | **`0 / 5,025` checks** |
| **Late-Game War (Quick Combat/Move ON)** | `177 → 187` | `7.9s / turn` | `2.70s / turn` | **`2.92×`** | **`0 / 275` checks** |
| **Huge Map + 41 City-States (54 players)** | `0 → 110` | `14.81s / turn` | `2.93s / turn` | **`5.05×`** | **`0 / 5,994` checks** |

`1,628.56s` of stock turn time becomes `322.62s` on the Huge map run alone — same game, 5.05× less waiting, and still 0 crashes across the whole 110 turns.

Across all **11,294 turn checks**, not a single city, unit, tile, or number differed from the original game. (During testing we also found and fixed 4 subtle bugs from v1.0.0 that caused small differences after Turn 20–80, and built with Firaxis's original compiler settings so math rounds identically.)

---

## Install on Windows

1. Download **`civ5-bnw-optimizer-v1.2.1-universal-x86.zip`** from [Releases](https://github.com/testing844/civ5-performance-optimizer/releases/latest).
2. Close Civ V and unzip the file anywhere.
3. Double-click **`Install.bat`** (auto-finds Steam, backs up your original file, and optionally enables Quick Combat/Movement and VSync fixes).
4. Launch Civ V normally from Steam.

**To uninstall:** double-click **`Uninstall.bat`** (or use Steam → *Verify integrity of game files*).

---

## Install on Linux / Steam Deck

> Civ V's old native Linux version cannot load custom game DLLs (same as Vox Populi). Running the Windows version through **Steam Play (Proton)** fixes this and works out of the box.

1. In Steam: right-click **Sid Meier's Civilization V** → **Properties** → **Compatibility** → check *Force the use of a specific Steam Play compatibility tool* → pick **Proton Experimental** (or Proton 9.0+).
2. Let Steam download the Windows files, then download **`civ5-bnw-optimizer-v1.2.1-linux-proton.tar.gz`** from [Releases](https://github.com/testing844/civ5-performance-optimizer/releases/latest) and run:
   ```bash
   tar -xzf civ5-bnw-optimizer-v1.2.1-linux-proton.tar.gz
   cd civ5-bnw-optimizer-v1.2.1
   ./install_linux.sh
   ```
3. **To uninstall:** run `./uninstall_linux.sh`.

---

## What It Speeds Up

- **Removes dead wait time between AI turns:** Civ V normally pauses ~0.1s between AI slices; the optimizer runs them back-to-back while still pausing cleanly for diplomacy popups, animations, and game events.
- **Faster unit pathfinding:** Cleaner memory layout and faster movement/ZOC checks while keeping exact original tie-breaking.
- **Faster city, trade, and scout logic:** Skips redundant city recalculations, stops checking trade routes once one valid route is found, and avoids re-scanning unreachable map tiles.
- **Waves 32–41 (`v1.2.0`):** tighter frame syncing keeps Huge 41-City-State maps and older CPUs stable, plus faster citizen reallocation, trade-route pruning, and CPU savings in missionary, garrison, tactical, worker, and pathfinder logic.
- **Wave 42 (`v1.2.1`):** hands control back to the game engine at the end of every human singleplayer AI turn (`m_iNumActive == 0` before `doTurn()`), so turn boundaries run in stock order again — human singleplayer autosaves stay in sync and end-of-turn hangs are gone.

---

## Technical Details & Building From Source

- Full benchmark breakdown, profiling data, and bug root causes: [`BENCHMARKS.md`](BENCHMARKS.md)
- Source patch for Steam's official Civ V SDK (`1.0.3.279`): [`patches/vanilla_bnw_103279_wave42_verified.patch`](patches/vanilla_bnw_103279_wave42_verified.patch)
- Build script (`scripts/build_vc9.py`) & turn-by-turn diff checker (`tests/verify_determinism.py`) included.
- Requires a legitimate copy of **Civ V: Brave New World (v1.0.3.279)**. On Windows 11, if *Smart App Control* is turned On, Windows may block unsigned community DLLs — run `Uninstall.bat` to revert immediately.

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
