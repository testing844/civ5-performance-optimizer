# Genetic Algorithm (GA) Optimizer for Civilization V Zen 5 Engine & LLVM 20.1.8 Codegen
# Evolves compiler flags + zero-gameplay-change engine parameters against cv5_bench.cpp
# with hard 64-bit bit-exact checksum enforcement.

import csv
import json
import os
import random
import re
import subprocess
import sys
import time
from pathlib import Path

BENCH_DIR = Path(__file__).resolve().parent
ROOT = BENCH_DIR.parent
BENCH_CPP = BENCH_DIR / 'cv5_bench.cpp'
BUILD_TMP = BENCH_DIR / 'ga_tmp'
BUILD_TMP.mkdir(parents=True, exist_ok=True)

LLVM_BIN = Path(os.environ.get('LLVM_BIN', str(ROOT / 'toolchain' / 'llvm' / 'bin')))
VC9_ROOT = Path(os.environ.get('VC9_ROOT', str(ROOT / 'toolchain' / 'vc9' / 'Microsoft' / 'Visual C++ for Python' / '9.0')))
CL = str(LLVM_BIN / 'clang-cl.exe')
LINK = str(LLVM_BIN / 'lld-link.exe')

INC_PATHS = [
    str(VC9_ROOT / 'WinSDK' / 'Include'),
    str(VC9_ROOT / 'VC' / 'include'),
]
LIB_PATHS = [
    str(VC9_ROOT / 'WinSDK' / 'Lib'),
    str(VC9_ROOT / 'VC' / 'lib'),
]
os.environ['PATH'] = f"{VC9_ROOT / 'WinSDK' / 'Bin'};{VC9_ROOT / 'VC' / 'bin'};" + os.environ.get('PATH', '')

# 15-gene search space: 11 LLVM 20.1.8 Zen 5 codegen/LTO genes + 4 zero-gameplay-change algorithmic genes
GENE_SPACE = {
    # Compiler / LLVM backend genes (all valid with clang-cl -m32 -march=znver5 + lld-link)
    'opt_flag':           ['/O2', '/Ox', '/O2 /Ot'],
    'lto_mode':           ['-flto=thin', '-flto'],
    'inline_thresh':      [150, 225, 325, 450, 600],
    'inlinehint_thresh':  [325, 500, 750],
    'unroll_thresh':      [150, 250, 400, 600],
    'unroll_max_count':   [0, 4, 8, 16],
    'unroll_partial':     [0, 1],
    'unroll_runtime':     [0, 1],
    'gvn_hoist':          [0, 1],
    'loop_distribute':    [0, 1],
    'align_funcs':        [0, 16, 32, 64],
    # Zero-gameplay-change engine parameter genes
    'astar_heap_arity':   [2, 4, 8],
    'astar_open_reserve': [128, 256, 512, 1024],
    'danger_shrink_cap':  [8, 16, 32, 64],
    'plot_prefetch_dist': [0, 2, 4, 8],
}

# Current baseline chromosome matching our pre-GA build_zen5.py + Loop 14 DLL
BASELINE_CHROM = {
    'opt_flag':           '/Ox',
    'lto_mode':           '-flto',
    'inline_thresh':      225,
    'inlinehint_thresh':  325,
    'unroll_thresh':      150,
    'unroll_max_count':   0,
    'unroll_partial':     0,
    'unroll_runtime':     0,
    'gvn_hoist':          0,
    'loop_distribute':    0,
    'align_funcs':        0,
    'astar_heap_arity':   2,
    'astar_open_reserve': 256,
    'danger_shrink_cap':  16,
    'plot_prefetch_dist': 0,
}

BENCH_RE = re.compile(
    r'BENCH_OK checksum=([0-9a-f]+) total_ms=([\d.]+) weighted_ms=([\d.]+) '
    r'k1_astar=([\d.]+) k2_tact=([\d.]+) k3_danger=([\d.]+) k4_plot=([\d.]+) '
    r'k5_city=([\d.]+) k6_player=([\d.]+)'
)

def chrom_key(c):
    return tuple((k, c[k]) for k in sorted(GENE_SPACE.keys()))

def build_flags(c):
    # Note: in LTO mode, LLVM pass flags must also be passed to lld-link via /mllvm: so Full-LTO/ThinLTO codegen uses them!
    cl_flags = [
        '-m32',
        '-fms-compatibility-version=15.00',
        '-march=znver5',
        '-mno-avx512f',
        '-mstackrealign',
        '/c', '/MD', '/GS', '/EHsc', '/fp:precise', '/Zc:wchar_t',
        c['opt_flag'], '/Ob2', c['lto_mode'],
        f"/DASTAR_HEAP_ARITY={c['astar_heap_arity']}",
        f"/DASTAR_OPEN_RESERVE={c['astar_open_reserve']}",
        f"/DDANGER_SHRINK_CAP={c['danger_shrink_cap']}",
        f"/DPLOT_PREFETCH_DIST={c['plot_prefetch_dist']}",
    ]
    if c['align_funcs'] > 0:
        cl_flags.append(f"-falign-functions={c['align_funcs']}")

    mllvm_opts = [
        f"-inline-threshold={c['inline_thresh']}",
        f"-inlinehint-threshold={c['inlinehint_thresh']}",
        f"-unroll-threshold={c['unroll_thresh']}",
    ]
    if c['unroll_max_count'] > 0:
        mllvm_opts.append(f"-unroll-max-count={c['unroll_max_count']}")
    if c['unroll_partial']:
        mllvm_opts.append('-unroll-allow-partial')
    if c['unroll_runtime']:
        mllvm_opts.append('-unroll-runtime')
    if c['gvn_hoist']:
        mllvm_opts.append('-enable-gvn-hoist')
    if c['loop_distribute']:
        mllvm_opts.append('-enable-loop-distribute')

    for opt in mllvm_opts:
        cl_flags.append(f'-mllvm {opt}')
    for inc in INC_PATHS:
        cl_flags.append(f'/imsvc"{inc}"')

    link_flags = [
        '/MACHINE:x86', '/SUBSYSTEM:CONSOLE', '/LTCG', '/OPT:REF', '/OPT:ICF',
    ]
    for opt in mllvm_opts:
        link_flags.append(f'/mllvm:{opt}')
    for lp in LIB_PATHS:
        link_flags.append(f'/LIBPATH:"{lp}"')
    return cl_flags, link_flags, mllvm_opts

def evaluate(c, eval_id, expected_checksum=None, iters=7):
    obj_path = BUILD_TMP / f'cand_{eval_id}.obj'
    exe_path = BUILD_TMP / f'cand_{eval_id}.exe'
    cl_flags, link_flags, mllvm_opts = build_flags(c)

    t0 = time.time()
    cmd_cl = f'"{CL}" "{BENCH_CPP}" /Fo"{obj_path}" ' + ' '.join(cl_flags)
    cp = subprocess.run(cmd_cl, capture_output=True, text=True)
    if cp.returncode != 0:
        return {'ok': False, 'err': 'compile: ' + cp.stderr[-400:]}

    cmd_lk = f'"{LINK}" /OUT:"{exe_path}" "{obj_path}" kernel32.lib msvcrt.lib ' + ' '.join(link_flags)
    cp = subprocess.run(cmd_lk, capture_output=True, text=True)
    if cp.returncode != 0:
        return {'ok': False, 'err': 'link: ' + cp.stderr[-400:]}
    compile_s = time.time() - t0

    # Run benchmark pinned to Zen 5 Core 2 (LP 4, 0x10) so running Civ 5 on Core 0/1 is undisturbed
    cp = subprocess.run([str(exe_path), str(iters), '0x10'], capture_output=True, text=True, timeout=60)
    if cp.returncode != 0:
        return {'ok': False, 'err': f'run rc={cp.returncode}: {cp.stdout} {cp.stderr}'}

    m = BENCH_RE.search(cp.stdout)
    if not m:
        return {'ok': False, 'err': f'parse failed: {cp.stdout}'}

    chk = m.group(1)
    if expected_checksum is not None and chk != expected_checksum:
        return {'ok': False, 'err': f'CHECKSUM_VIOLATION got={chk} expected={expected_checksum}'}

    exe_size = exe_path.stat().st_size
    try:
        obj_path.unlink()
        exe_path.unlink()
    except OSError:
        pass

    return {
        'ok': True,
        'checksum': chk,
        'total_ms': float(m.group(2)),
        'weighted_ms': float(m.group(3)),
        'k1_astar': float(m.group(4)),
        'k2_tact': float(m.group(5)),
        'k3_danger': float(m.group(6)),
        'k4_plot': float(m.group(7)),
        'k5_city': float(m.group(8)),
        'k6_player': float(m.group(9)),
        'exe_bytes': exe_size,
        'compile_s': round(compile_s, 2),
        'mllvm_opts': mllvm_opts,
    }

def random_chrom(rng):
    return {k: rng.choice(vals) for k, vals in GENE_SPACE.items()}

def crossover(rng, p1, p2):
    child = {}
    for k in GENE_SPACE:
        child[k] = p1[k] if rng.random() < 0.5 else p2[k]
    return child

def mutate(rng, c, rate):
    out = dict(c)
    for k, vals in GENE_SPACE.items():
        if rng.random() < rate:
            out[k] = rng.choice(vals)
    return out

def main():
    pop_size = int(sys.argv[1]) if len(sys.argv) > 1 else 14
    num_gens = int(sys.argv[2]) if len(sys.argv) > 2 else 6
    iters = int(sys.argv[3]) if len(sys.argv) > 3 else 7
    rng = random.Random(20261129)

    print(f'=== Civ 5 Zen 5 Genetic Algorithm Optimizer (Pop={pop_size}, Gens={num_gens}, Iters={iters}) ===', flush=True)
    base_res = evaluate(BASELINE_CHROM, 'baseline', expected_checksum=None, iters=iters + 2)
    if not base_res['ok']:
        print('BASELINE FAILED:', base_res['err'], flush=True)
        sys.exit(1)

    expected_chk = base_res['checksum']
    base_w = base_res['weighted_ms']
    print(
        f"BASELINE: checksum={expected_chk} weighted={base_w:.3f}ms total={base_res['total_ms']:.3f}ms "
        f"[K1={base_res['k1_astar']:.2f} K2={base_res['k2_tact']:.2f} K3={base_res['k3_danger']:.2f} "
        f"K4={base_res['k4_plot']:.2f} K5={base_res['k5_city']:.2f} K6={base_res['k6_player']:.2f}]",
        flush=True
    )

    cache = {chrom_key(BASELINE_CHROM): base_res}
    eval_counter = 0

    # Seed Gen 0: Baseline + targeted heuristic seeds + random exploration
    population = [dict(BASELINE_CHROM)]
    # Seed a 4-ary heap variant and an aggressive Zen 5 inline/unroll variant
    s1 = dict(BASELINE_CHROM); s1['astar_heap_arity'] = 4; population.append(s1)
    s2 = dict(BASELINE_CHROM); s2['astar_heap_arity'] = 4; s2['inline_thresh'] = 450; s2['unroll_thresh'] = 400; s2['align_funcs'] = 32; population.append(s2)
    while len(population) < pop_size:
        population.append(random_chrom(rng))

    history = []
    best_overall = (BASELINE_CHROM, base_res)

    for gen in range(num_gens):
        gen_t0 = time.time()
        scored = []
        for idx, ch in enumerate(population):
            k = chrom_key(ch)
            if k in cache:
                res = cache[k]
            else:
                eval_counter += 1
                res = evaluate(ch, f'g{gen}_{eval_counter}', expected_checksum=expected_chk, iters=iters)
                cache[k] = res
            score = res['weighted_ms'] if res['ok'] else 1e9
            scored.append((score, ch, res))

        scored.sort(key=lambda x: x[0])
        valid = [x for x in scored if x[2]['ok']]
        best_score, best_ch, best_res = valid[0]
        med_score = valid[len(valid) // 2][0]
        worst_score = valid[-1][0]
        gain_pct = 100.0 * (base_w - best_score) / base_w

        if best_score < best_overall[1]['weighted_ms']:
            best_overall = (dict(best_ch), best_res)

        print(
            f"Gen {gen}: best={best_score:.3f}ms ({gain_pct:+.2f}% vs base) | med={med_score:.3f}ms | worst={worst_score:.3f}ms | "
            f"K1={best_res['k1_astar']:.2f} K2={best_res['k2_tact']:.2f} K3={best_res['k3_danger']:.2f} "
            f"K4={best_res['k4_plot']:.2f} K5={best_res['k5_city']:.2f} K6={best_res['k6_player']:.2f} | "
            f"heap={best_ch['astar_heap_arity']} inl={best_ch['inline_thresh']} unr={best_ch['unroll_thresh']} ({time.time()-gen_t0:.1f}s)",
            flush=True
        )
        history.append({
            'gen': gen,
            'best_weighted_ms': best_score,
            'median_weighted_ms': med_score,
            'worst_weighted_ms': worst_score,
            'gain_pct': round(gain_pct, 2),
            'best_total_ms': best_res['total_ms'],
            'best_chrom': best_ch,
            'best_kernels': {k: best_res[k] for k in ('k1_astar', 'k2_tact', 'k3_danger', 'k4_plot', 'k5_city', 'k6_player')},
        })

        # Produce next generation: Elitism (top 2) + 3-way tournament + uniform crossover + adaptive mutation
        if gen < num_gens - 1:
            mut_rate = 0.24 - (0.12 * gen / max(1, num_gens - 1))
            next_pop = [dict(valid[0][1]), dict(valid[1][1])]
            while len(next_pop) < pop_size:
                t1 = min(rng.sample(valid, min(3, len(valid))), key=lambda x: x[0])[1]
                t2 = min(rng.sample(valid, min(3, len(valid))), key=lambda x: x[0])[1]
                child = crossover(rng, t1, t2) if rng.random() < 0.80 else dict(t1)
                child = mutate(rng, child, mut_rate)
                next_pop.append(child)
            population = next_pop

    # Final high-precision verification run (15 iterations) comparing Baseline vs Best GA Winner head-to-head!
    print('\n=== Final Head-to-Head Verification (15 iterations on Zen 5 Core 2) ===', flush=True)
    v_base = evaluate(BASELINE_CHROM, 'verify_base', expected_checksum=expected_chk, iters=15)
    v_best = evaluate(best_overall[0], 'verify_best', expected_checksum=expected_chk, iters=15)
    final_w_gain = 100.0 * (v_base['weighted_ms'] - v_best['weighted_ms']) / v_base['weighted_ms']
    final_t_gain = 100.0 * (v_base['total_ms'] - v_best['total_ms']) / v_base['total_ms']
    print(f"VERIFY BASELINE: weighted={v_base['weighted_ms']:.3f}ms total={v_base['total_ms']:.3f}ms | K1={v_base['k1_astar']:.2f} K2={v_base['k2_tact']:.2f} K3={v_base['k3_danger']:.2f} K4={v_base['k4_plot']:.2f} K5={v_base['k5_city']:.2f} K6={v_base['k6_player']:.2f}", flush=True)
    print(f"VERIFY GA-BEST : weighted={v_best['weighted_ms']:.3f}ms total={v_best['total_ms']:.3f}ms | K1={v_best['k1_astar']:.2f} K2={v_best['k2_tact']:.2f} K3={v_best['k3_danger']:.2f} K4={v_best['k4_plot']:.2f} K5={v_best['k5_city']:.2f} K6={v_best['k6_player']:.2f}", flush=True)
    print(f"VERIFIED GAIN  : weighted={final_w_gain:+.2f}% | total={final_t_gain:+.2f}% | checksum={v_best['checksum']} (BIT-EXACT)", flush=True)
    print('WINNING CHROMOSOME:', json.dumps(best_overall[0], indent=2), flush=True)

    # Save results
    out_json = BENCH_DIR / 'ga_results.json'
    out_json.write_text(json.dumps({
        'unique_evals': len(cache),
        'expected_checksum': expected_chk,
        'baseline_verify': v_base,
        'winner_verify': v_best,
        'winner_chrom': best_overall[0],
        'weighted_gain_pct': round(final_w_gain, 2),
        'total_gain_pct': round(final_t_gain, 2),
        'history': history,
    }, indent=2), encoding='utf-8')

    out_csv = BENCH_DIR / 'ga_evolution.csv'
    with open(out_csv, 'w', newline='', encoding='utf-8') as f:
        w = csv.writer(f)
        w.writerow(['Gen', 'BestWeightedMs', 'MedianWeightedMs', 'WorstWeightedMs', 'GainPct', 'K1_AStar', 'K2_Tact', 'K3_Danger', 'K4_Plot', 'K5_City', 'K6_Player', 'HeapArity', 'InlineThresh', 'UnrollThresh'])
        for h in history:
            bc = h['best_chrom']
            bk = h['best_kernels']
            w.writerow([h['gen'], h['best_weighted_ms'], h['median_weighted_ms'], h['worst_weighted_ms'], h['gain_pct'],
                        bk['k1_astar'], bk['k2_tact'], bk['k3_danger'], bk['k4_plot'], bk['k5_city'], bk['k6_player'],
                        bc['astar_heap_arity'], bc['inline_thresh'], bc['unroll_thresh']])
    print(f'Saved GA results to {out_json} and {out_csv}', flush=True)

if __name__ == '__main__':
    main()
