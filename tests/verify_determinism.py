#!/usr/bin/env python3
"""
Bit-exact multi-turn determinism & speedup comparator for Civilization V (BNW 1.0.3.279).

Compares two Lua.log files produced with the read-only DETCHECK TurnProcessing.lua logger
across every turn and every civ/city-state/barbarian (score, gold, science, culture, faith,
happiness, current tech, every city's coordinates/population/production/damage, and every
unit's type/coordinates/damage/XP). Exits non-zero on ANY single diff.

Usage:
  python tests/verify_determinism.py --baseline stock_Lua.log --candidate opt_Lua.log --max-turn 200
"""
import argparse
import re
import sys
from pathlib import Path


def load_detcheck(lua_log: Path):
    rows, ts = {}, {}
    for ln in lua_log.read_text(encoding="latin-1", errors="replace").splitlines():
        m = re.match(r"^\[(\d+\.\d+)\]\s+TurnProcessing:\s+(DETCHECK\|T=(\d+)\|P=(\d+)\|.+)$", ln)
        if m:
            t_s, payload, t, p = float(m.group(1)), m.group(2), int(m.group(3)), int(m.group(4))
            rows[(t, p)] = payload
            if p == 0:
                ts[t] = t_s
    return rows, ts


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--baseline", required=True, help="Steam Stock 1.0.3.279 Lua.log")
    ap.add_argument("--candidate", required=True, help="Optimized DLL Lua.log")
    ap.add_argument("--max-turn", type=int, default=99999, help="Maximum turn to compare (inclusive)")
    args = ap.parse_args()

    ref, rts = load_detcheck(Path(args.baseline))
    cand, cts = load_detcheck(Path(args.candidate))
    turns = sorted(t for t in ({t for t, _ in ref} & {t for t, _ in cand}) if t <= args.max_turn)
    if not turns:
        print("FAIL: No overlapping DETCHECK turns found.")
        sys.exit(1)

    total, diffs = 0, []
    for t in turns:
        for p in sorted(p for tt, p in ref if tt == t):
            total += 1
            if ref[(t, p)] != cand.get((t, p)):
                diffs.append((t, p, ref[(t, p)], cand.get((t, p), "<MISSING>")))

    t0, t1 = turns[0], turns[-1]
    n_turns = max(1, t1 - t0)
    r_dur = rts[t1] - rts[t0]
    c_dur = cts[t1] - cts[t0]
    speedup = r_dur / c_dur if c_dur > 0 else 0.0

    print(f"Turns T{t0}..T{t1} ({total} player-turn snapshots)")
    print(f"  Baseline : {r_dur:.2f}s ({r_dur/n_turns:.2f}s/turn)")
    print(f"  Candidate: {c_dur:.2f}s ({c_dur/n_turns:.2f}s/turn)  [{speedup:.2f}x speedup]")
    print(f"  Diffs    : {len(diffs)} / {total}")

    if diffs:
        ft, fp, ra, ca = diffs[0]
        print(f"FIRST DIVERGENCE at Turn {ft}, Player {fp}:")
        fa = dict(re.findall(r"([A-Za-z]+)=([^|]+)", ra))
        fb = dict(re.findall(r"([A-Za-z]+)=([^|]+)", ca))
        for k in fa:
            if fa[k] != fb.get(k):
                print(f"  {k}: {fa[k][:140]}  -->  {fb.get(k, '')[:140]}")
        sys.exit(1)

    print("PASS: 100% bit-exact identical!")
    sys.exit(0)


if __name__ == "__main__":
    main()
