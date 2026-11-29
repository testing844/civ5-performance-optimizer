#!/usr/bin/env python3
"""
Portable Clang/LLVM + VC9 ABI builder for Sid Meier's Civilization V (Brave New World)
CvGameCore_Expansion2.dll.

LEGAL NOTE:
This script requires you to supply your own legally installed copy of the official
Sid Meier's Civilization V SDK (CvGameCoreDLL source + Firaxis static libraries),
LLVM/Clang (clang-cl + lld-link + llvm-readobj), and Visual C++ 9.0 (VS2008 / VC++ for Python 9.0)
headers and import libraries for exact MSVCR90/MSVCP90 ABI compatibility.
"""

import argparse
import ctypes
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path


def isolate_build_if_game_running(default_workers: int, ecore_mask: int) -> int:
    """Keep background builds off P-cores when Civ 5 is running."""
    if sys.platform != "win32":
        return default_workers
    try:
        out = subprocess.check_output(
            ["tasklist", "/FI", "IMAGENAME eq CivilizationV_DX11.exe"],
            text=True,
            stderr=subprocess.DEVNULL,
        )
        if "CivilizationV_DX11.exe" in out:
            k32 = ctypes.windll.kernel32
            h = k32.GetCurrentProcess()
            if ecore_mask:
                k32.SetProcessAffinityMask(h, ctypes.c_size_t(ecore_mask))
            k32.SetPriorityClass(h, 0x00004000)  # BELOW_NORMAL_PRIORITY_CLASS
            workers = min(8, default_workers)
            print(f"[Build Isolation] Civ 5 running -> BelowNormal priority, {workers} workers")
            return workers
    except Exception:
        pass
    return default_workers


def parse_vcproj_cpps(vcproj_path: Path):
    text = vcproj_path.read_text(encoding="latin-1")
    cpps = re.findall(r'RelativePath="([^"]+\.cpp)"', text, re.I)
    out = []
    for rel in cpps:
        rel_norm = rel.lstrip(".\\")
        if rel_norm.lower() == "_precompile.cpp":
            continue
        out.append(rel_norm)
    return out


def main():
    parser = argparse.ArgumentParser(description="Build Vanilla BNW CvGameCore_Expansion2.dll with Clang/LLVM + VC9 ABI")
    parser.add_argument("--sdk-dir", required=True, type=Path, help="Path to Civ 5 SDK root containing CvGameCoreDLL_Expansion2/")
    parser.add_argument("--llvm-bin", required=True, type=Path, help="Path to LLVM bin directory (clang-cl.exe, lld-link.exe, llvm-readobj.exe)")
    parser.add_argument("--vc9-root", required=True, type=Path, help="Path to VC9 root containing VC/ and WinSDK/")
    parser.add_argument("--out-dir", type=Path, default=None, help="Output directory (default: <sdk-dir>/clang-output/Release-Optimized)")
    parser.add_argument("--arch", default="native", help="Clang -march target (default: native; or x86-64-v3 for portable AMD Zen/Intel Haswell+, znver2/3/4/5, alderlake, etc.)")
    parser.add_argument("--thin", action="store_true", help="Use ThinLTO (-flto=thin) instead of Full LTO (-flto)")
    parser.add_argument("--workers", type=int, default=max(4, (os.cpu_count() or 8) - 2), help="Parallel compile workers")
    parser.add_argument("--ecore-mask", type=lambda x: int(x, 0), default=0, help="Optional affinity mask if Civ 5 is running (0 = disabled, e.g. 0xFFFF00 for Zen 5c E-cores)")
    parser.add_argument("--clang-compat-cpp", type=Path, default=None, help="Optional clang compatibility shim .cpp")
    parser.add_argument("--fireworks-obj", type=Path, default=None, help="Optional rebuilt FireWorksWin32.obj if SDK .lib uses LTCG")
    parser.add_argument("--worldbuilder-obj", type=Path, default=None, help="Optional rebuilt CvWorldBuilderMapWin32.obj if SDK .lib uses LTCG")
    args = parser.parse_args()

    t0 = time.time()
    repo = args.sdk_dir.resolve()
    proj_dir = repo / "CvGameCoreDLL_Expansion2"
    vcproj = proj_dir / "CvGameCoreDLL_Expansion2.vcproj"
    if not vcproj.exists():
        sys.exit(f"ERROR: Could not find {vcproj}")

    cl = str(args.llvm_bin / "clang-cl.exe")
    link = str(args.llvm_bin / "lld-link.exe")
    readobj = str(args.llvm_bin / "llvm-readobj.exe")

    max_workers = isolate_build_if_game_running(args.workers, args.ecore_mask)
    lto_flag = "-flto=thin" if args.thin else "-flto"
    lto_label = "GA-ThinLTO" if args.thin else "GA-FullLTO"

    out_dir = (args.out_dir or (repo / "clang-output" / f"Release-{args.arch}")).resolve()
    obj_dir = out_dir / "obj"
    obj_dir.mkdir(parents=True, exist_ok=True)
    out_dll = out_dir / "CvGameCore_Expansion2.dll"

    include_paths = [
        str(repo / "CvGameCoreDLL_Expansion2"),
        str(repo / "CvWorldBuilderMap" / "include"),
        str(repo / "CvGameCoreDLLUtil" / "include"),
        str(repo / "CvLocalization" / "include"),
        str(repo / "CvGameDatabase" / "include"),
        str(repo / "FirePlace" / "include"),
        str(repo / "FirePlace" / "include" / "FireWorks"),
        str(repo / "ThirdPartyLibs" / "Lua51" / "include"),
    ]
    sys_include_paths = [
        str(args.vc9_root / "WinSDK" / "Include"),
        str(args.vc9_root / "VC" / "include"),
    ]
    lib_paths = [
        str(args.vc9_root / "WinSDK" / "Lib"),
        str(args.vc9_root / "VC" / "lib"),
        str(repo / "CvWorldBuilderMap" / "lib"),
        str(repo / "CvGameCoreDLLUtil" / "lib"),
        str(repo / "CvLocalization" / "lib"),
        str(repo / "CvGameDatabase" / "lib"),
        str(repo / "FirePlace" / "lib"),
        str(repo / "ThirdPartyLibs" / "Lua51" / "lib"),
    ]
    libs = [
        str(args.worldbuilder_obj) if args.worldbuilder_obj else "CvWorldBuilderMapWin32.lib",
        "CvGameCoreDLLUtilWin32.lib",
        "CvLocalizationWin32.lib",
        "CvGameDatabaseWin32.lib",
        str(args.fireworks_obj) if args.fireworks_obj else "FireWorksWin32.lib",
        "FLuaWin32.lib",
        "lua51_Win32.lib",
        "winmm.lib",
        "kernel32.lib",
        "user32.lib",
        "ole32.lib",
        "advapi32.lib",
        "psapi.lib",
        "dbghelp.lib",
        "msvcrt.lib",
    ]
    predefs = [
        "FXS_IS_DLL",
        "WIN32",
        "NDEBUG",
        "_WINDOWS",
        "_USRDLL",
        "CVGAMECOREDLL_EXPORTS",
        "FINAL_RELEASE",
        "_CRT_SECURE_NO_WARNINGS",
        "_ALLOW_KEYWORD_MACROS",
    ]

    cpps = parse_vcproj_cpps(vcproj)
    print(f"Parsed {len(cpps)} C++ files from Vanilla BNW .vcproj")

    # GA-tuned LLVM thresholds (from bench/ga_engine_optimizer.py) + 32-bit x86 VC9 ABI
    common_flags = [
        "-m32",
        "-fms-compatibility-version=15.00",
        "-fms-extensions",
        "-fms-compatibility",
        "-fdelayed-template-parsing",
        f"-march={args.arch}",
        "-mno-avx512f",
        "-mstackrealign",
        "-Wno-everything",
        "/c", "/nologo", "/O2", "/Ob2", "/Oi", "/Oy", "/MD", "/GS", "/EHsc", "/fp:precise", "/GR",
        lto_flag,
        "-mllvm", "-inline-threshold=600",
        "-mllvm", "-inlinehint-threshold=750",
        "-mllvm", "-unroll-threshold=600",
    ]
    for p in include_paths:
        common_flags.append(f"/I{p}")
    for p in sys_include_paths:
        common_flags.append(f"/imsvc{p}")
    for d in predefs:
        common_flags.append(f"/D{d}")

    # 1. Build PCH
    pch_file = obj_dir / "CvGameCoreDLLPCH.pch"
    pch_obj = obj_dir / "_precompile.obj"
    print("1/3 Building Vanilla BNW precompiled header...")
    tp = time.time()
    cmd_pch = [cl] + common_flags + [
        "/YcCvGameCoreDLLPCH.h",
        f"/Fp{pch_file}",
        f"/Fo{pch_obj}",
        str(proj_dir / "_precompile.cpp"),
    ]
    r = subprocess.run(cmd_pch, capture_output=True, text=True)
    if r.returncode != 0:
        print("PCH FAILED:\n", r.stdout, r.stderr)
        sys.exit(1)
    print(f"PCH built in {time.time() - tp:.1f}s")

    # 2. Build all CPPs in parallel
    print(f"2/3 Compiling {len(cpps)} C++ files with {max_workers} workers ({lto_label}, -march={args.arch})...")
    tc = time.time()
    objs = [str(pch_obj)]
    errors = []

    def compile_one(rel):
        src = proj_dir / rel
        safe = rel.replace("\\", "_").replace("/", "_")
        obj = obj_dir / (safe[:-4] + ".obj")
        cmd = [cl] + common_flags + [
            "/YuCvGameCoreDLLPCH.h",
            f"/Fp{pch_file}",
            f"/Fo{obj}",
            str(src),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True)
        return rel, str(obj), res.returncode, res.stdout, res.stderr

    with ThreadPoolExecutor(max_workers=max_workers) as ex:
        futs = [ex.submit(compile_one, c) for c in cpps]
        for f in as_completed(futs):
            rel, obj, rc, out, err = f.result()
            if rc != 0:
                errors.append((rel, out, err))
            else:
                objs.append(obj)

    if errors:
        print(f"COMPILE FAILED on {len(errors)} files:")
        for rel, out, err in errors:
            print(f"--- {rel} ---\n{err[:2500]}")
        sys.exit(1)
    print(f"Compiled all {len(cpps)} C++ files in {time.time() - tc:.1f}s")

    if args.clang_compat_cpp and args.clang_compat_cpp.exists():
        clang_obj = obj_dir / "clang_compat.obj"
        rc_c = subprocess.run(
            [
                cl, "-m32", "-fms-compatibility-version=15.00", f"-march={args.arch}",
                "-mno-avx512f", "-Wno-everything", "/c", "/nologo", "/O2", "/MD", lto_flag,
                f"/I{args.vc9_root / 'WinSDK' / 'Include'}",
                f"/I{args.vc9_root / 'VC' / 'include'}",
                f"/Fo{clang_obj}", str(args.clang_compat_cpp),
            ],
            capture_output=True, text=True,
        )
        if rc_c.returncode == 0:
            objs.append(str(clang_obj))

    # 3. Link
    print(f"3/3 Linking CvGameCore_Expansion2.dll with lld-link ({lto_label})...")
    tl = time.time()
    rsp = obj_dir / "link.rsp"
    link_args = [
        "/DLL", "/NOLOGO", "/MACHINE:X86", "/SUBSYSTEM:WINDOWS",
        "/LARGEADDRESSAWARE", "/OPT:REF", "/OPT:ICF", "/FORCE:MULTIPLE",
        "/DYNAMICBASE", "/NXCOMPAT", "/MANIFEST:EMBED",
        "/mllvm:-inline-threshold=600",
        "/mllvm:-inlinehint-threshold=750",
        "/mllvm:-unroll-threshold=600",
        f"/DEF:{proj_dir / 'CvGameCoreDLL.def'}",
        f"/OUT:{out_dll}",
    ]
    for lp in lib_paths:
        link_args.append(f"/LIBPATH:{lp}")
    link_args.extend(objs)
    link_args.extend(libs)
    rsp.write_text("\n".join(f'"{a}"' for a in link_args), encoding="utf-8")
    rl = subprocess.run([link, f"@{rsp}"], capture_output=True, text=True)
    if rl.returncode != 0:
        print("LINK FAILED:\n", rl.stdout, rl.stderr)
        sys.exit(1)
    sz_mb = out_dll.stat().st_size / (1024 * 1024)
    print(f"Linked CvGameCore_Expansion2.dll ({sz_mb:.2f} MB) in {time.time() - tl:.1f}s")

    # 4. Verify exact VC9 ABI imports & DllGetGameContext export
    imp_out = subprocess.check_output([readobj, "--coff-imports", str(out_dll)], text=True)
    imps_full = [m.strip() for m in re.findall(r"^\s*Name:\s*(.+\.dll)\s*$", imp_out, re.M | re.I)]
    print("Full DLL Imports:", ", ".join(imps_full))
    exp_out = subprocess.check_output([readobj, "--coff-exports", str(out_dll)], text=True)
    assert "DllGetGameContext" in exp_out, "Missing DllGetGameContext export!"
    print(f"SUCCESS! Built {out_dll} in {time.time() - t0:.1f}s")


if __name__ == "__main__":
    main()
