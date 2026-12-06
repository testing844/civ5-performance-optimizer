#!/usr/bin/env python3
"""
Parallel native MSVC 2008 (VC9) builder for Civilization V: Brave New World (1.0.3.279).
Matches Firaxis's official .vcproj Release flags (/Ox /Ob2 /Oi /Oy /MD /GS- /Gy /EHsc /fp:strict /GR)
and embeds the Win32 manifest via mt.exe for 100% x87 floating-point parity with Steam Stock 1.0.3.279.

Usage:
  python scripts/build_vc9.py \
    --sdk-root "C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization V SDK\CvGameCoreSource" \
    --vc9-root "C:\Users\<you>\AppData\Local\Programs\Common\Microsoft\Visual C++ for Python\9.0" \
    --proj-dir "path\to\patched\CvGameCoreDLL_Expansion2" \
    --out-dir "build_out"
"""
import argparse, os, re, subprocess, time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sdk-root", default=os.environ.get("CIV5_SDK_ROOT", r"C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization V SDK\CvGameCoreSource"))
    ap.add_argument("--vc9-root", default=os.environ.get("VC9_ROOT", r"C:\Program Files (x86)\Common Files\Microsoft\Visual C++ for Python\9.0"))
    ap.add_argument("--proj-dir", required=True, help="Path to patched CvGameCoreDLL_Expansion2 directory")
    ap.add_argument("--out-dir", required=True, help="Output directory for CvGameCore_Expansion2.dll")
    ap.add_argument("--jobs", type=int, default=min(20, (os.cpu_count() or 8)))
    ap.add_argument("--force-pch", action="store_true")
    args = ap.parse_args()

    steam_sdk = Path(args.sdk_root)
    vc9_root = Path(args.vc9_root)
    proj_dir = Path(args.proj_dir).resolve()
    out_dir = Path(args.out_dir).resolve()
    obj_dir = out_dir / "obj"
    obj_dir.mkdir(parents=True, exist_ok=True)
    out_dll = out_dir / "CvGameCore_Expansion2.dll"

    cl = str(vc9_root / "VC" / "bin" / "cl.exe")
    link = str(vc9_root / "VC" / "bin" / "link.exe")
    mt = str(vc9_root / "WinSDK" / "Bin" / "mt.exe")

    env = os.environ.copy()
    env["PATH"] = f"{vc9_root / 'VC' / 'bin'};{vc9_root / 'WinSDK' / 'Bin'};" + env.get("PATH", "")

    includes = [
        Path("."),
        steam_sdk / "CvWorldBuilderMap" / "include",
        steam_sdk / "CvGameCoreDLLUtil" / "include",
        steam_sdk / "CvLocalization" / "include",
        steam_sdk / "CvGameDatabase" / "include",
        steam_sdk / "FirePlace" / "include",
        steam_sdk / "FirePlace" / "include" / "FireWorks",
        steam_sdk / "ThirdPartyLibs" / "Lua51" / "include",
        vc9_root / "WinSDK" / "Include",
        vc9_root / "VC" / "include",
    ]
    lib_paths = [
        vc9_root / "WinSDK" / "Lib",
        vc9_root / "VC" / "lib",
        steam_sdk / "CvWorldBuilderMap" / "lib",
        steam_sdk / "CvGameCoreDLLUtil" / "lib",
        steam_sdk / "CvLocalization" / "lib",
        steam_sdk / "CvGameDatabase" / "lib",
        steam_sdk / "FirePlace" / "lib",
        steam_sdk / "ThirdPartyLibs" / "Lua51" / "lib",
    ]
    libs = [
        "CvWorldBuilderMapWin32.lib", "CvGameCoreDLLUtilWin32.lib", "CvLocalizationWin32.lib",
        "CvGameDatabaseWin32.lib", "FireWorksWin32.lib", "FLuaWin32.lib", "lua51_Win32.lib",
        "winmm.lib", "kernel32.lib", "user32.lib", "ole32.lib", "advapi32.lib", "psapi.lib", "dbghelp.lib",
    ]
    predefs = [
        "FXS_IS_DLL", "WIN32", "NDEBUG", "_WINDOWS", "_USRDLL",
        "CVGAMECOREDLL_EXPORTS", "FINAL_RELEASE", "_CRT_SECURE_NO_WARNINGS",
    ]

    vcproj = (proj_dir / "CvGameCoreDLL_Expansion2.vcproj").read_text(encoding="latin-1")
    cpps = [
        r.lstrip(".\\")
        for r in re.findall(r'RelativePath="([^"]+\.cpp)"', vcproj, re.I)
        if r.lstrip(".\\").lower() != "_precompile.cpp"
    ]

    flags = ["/c", "/nologo", "/Ox", "/Ob2", "/Oi", "/Oy", "/MD", "/GS-", "/Gy", "/EHsc", "/fp:strict", "/GR", "/W0"]
    flags += [f"/I{p}" for p in includes] + [f"/D{d}" for d in predefs]

    t0 = time.time()
    pch = obj_dir / "CvGameCoreDLLPCH.pch"
    pch_obj = obj_dir / "_precompile.obj"
    newest_h = max(p.stat().st_mtime for p in proj_dir.rglob("*.h"))
    need_pch = args.force_pch or not pch.exists() or not pch_obj.exists() or newest_h > pch.stat().st_mtime
    if need_pch:
        r = subprocess.run(
            [cl] + flags + ["/YcCvGameCoreDLLPCH.h", f"/Fp{pch}", f"/Fo{pch_obj}", "_precompile.cpp"],
            cwd=str(proj_dir), capture_output=True, text=True, env=env,
        )
        if r.returncode != 0:
            raise RuntimeError(f"PCH failed:\n{r.stdout}\n{r.stderr}")

    pch_mt = pch.stat().st_mtime
    objs = [str(pch_obj)]
    to_comp = []
    for rel in cpps:
        src = proj_dir / rel
        obj = obj_dir / (rel.replace("\\", "_").replace("/", "_")[:-4] + ".obj")
        objs.append(str(obj))
        if need_pch or not obj.exists() or src.stat().st_mtime > obj.stat().st_mtime or pch_mt > obj.stat().st_mtime:
            to_comp.append((rel, obj))

    def comp(item):
        rel, obj = item
        res = subprocess.run(
            [cl] + flags + ["/YuCvGameCoreDLLPCH.h", f"/Fp{pch}", f"/Fo{obj}", rel],
            cwd=str(proj_dir), capture_output=True, text=True, env=env,
        )
        return rel, res.returncode, res.stdout, res.stderr

    if to_comp:
        with ThreadPoolExecutor(max_workers=args.jobs) as ex:
            for f in as_completed([ex.submit(comp, c) for c in to_comp]):
                rel, rc, out, err = f.result()
                if rc != 0:
                    raise RuntimeError(f"Failed {rel}:\n{out[:1500]}\n{err[:1500]}")

    rsp = obj_dir / "link.rsp"
    manifest = out_dir / "CvGameCore_Expansion2.dll.manifest"
    link_args = [
        "/DLL", "/NOLOGO", "/MACHINE:X86", "/SUBSYSTEM:WINDOWS", "/LARGEADDRESSAWARE",
        "/OPT:REF", "/OPT:ICF", "/DYNAMICBASE:NO", "/MANIFEST", f"/MANIFESTFILE:{manifest}",
        f"/DEF:{proj_dir / 'CvGameCoreDLL.def'}", f"/OUT:{out_dll}",
    ] + [f"/LIBPATH:{lp}" for lp in lib_paths] + objs + libs
    rsp.write_text("\n".join(f'"{a}"' for a in link_args), encoding="utf-8")
    rl = subprocess.run([link, f"@{rsp}"], capture_output=True, text=True, env=env)
    if rl.returncode != 0:
        raise RuntimeError(f"LINK failed:\n{rl.stdout}\n{rl.stderr}")
    if manifest.exists() and Path(mt).exists():
        subprocess.run([mt, "-nologo", "-manifest", str(manifest), f"-outputresource:{out_dll};2"], check=True, capture_output=True, text=True, env=env)
    print(f"VC9 built ({len(to_comp)} CPPs) -> {out_dll} ({out_dll.stat().st_size/1048576:.2f} MB) in {time.time()-t0:.1f}s")


if __name__ == "__main__":
    main()
