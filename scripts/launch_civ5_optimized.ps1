<#
.SYNOPSIS
    Launches official Steam Civilization V with hybrid-CPU P-core process affinity
    and AboveNormal priority, optionally staging user-built LuaJIT 2.1 and Vanilla BNW DLLs.
.PARAMETER PcoreMask
    Optional bitmask of performance logical processors for hybrid CPUs (default 0 = do not change affinity).
    Examples: 0xFF for 4 P-cores / 8 threads (Ryzen AI 9 / Intel), 0xFFFF for 8 P-cores / 16 threads.
#>
[CmdletBinding()]
param(
    [uint64]$PcoreMask = 0,
    [string]$SteamCiv5Dir = "",
    [switch]$SkipStaging
)

$ErrorActionPreference = 'SilentlyContinue'
$rootDir = Split-Path $PSScriptRoot -Parent
$backupDir = Join-Path $rootDir 'backups'
$iniScript = Join-Path $PSScriptRoot 'apply_ini_optimizations.ps1'

function Find-Civ5Dir {
    $cands = @(
        "C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization V",
        "C:\Program Files\Steam\steamapps\common\Sid Meier's Civilization V"
    )
    $sp = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($sp) {
        $sp = $sp -replace '/', '\'
        $cands += Join-Path $sp "steamapps\common\Sid Meier's Civilization V"
        $vdf = Join-Path $sp 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            foreach ($m in [regex]::Matches((Get-Content -Raw $vdf), '"path"\s+"([^"]+)"')) {
                $lib = $m.Groups[1].Value -replace '\\\\', '\'
                $cands += Join-Path $lib "steamapps\common\Sid Meier's Civilization V"
            }
        }
    }
    foreach ($c in $cands) {
        if ($c -and (Test-Path (Join-Path $c 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll'))) {
            return $c
        }
    }
    return "C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization V"
}

if (-not $SteamCiv5Dir) {
    $SteamCiv5Dir = Find-Civ5Dir
}

# Run this lightweight watchdog at BelowNormal priority so it never interferes with gameplay
try {
    [System.Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal'
} catch {}

if (-not (Get-Process -Name CivilizationV_DX11, CivilizationV -ErrorAction SilentlyContinue)) {
    if (Test-Path $iniScript) { & $iniScript | Out-Null }

    if (-not $SkipStaging) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

        # Stage user-built LuaJIT 2.1 drop-in if present
        $ljSrc = Join-Path $rootDir 'luajit\lua51_Win32.dll'
        $ljDst = Join-Path $SteamCiv5Dir 'lua51_Win32.dll'
        $ljBak = Join-Path $backupDir 'lua51_Win32.dll.orig'
        if (Test-Path $ljSrc) {
            if (-not (Test-Path $ljBak) -and (Test-Path $ljDst)) { Copy-Item $ljDst $ljBak -Force }
            Copy-Item $ljSrc $ljDst -Force
        }

        # Stage user-built Vanilla BNW CvGameCore_Expansion2.dll if present (either vanilla_bnw\ or release root)
        $vanSrc = Join-Path $rootDir 'vanilla_bnw\CvGameCore_Expansion2.dll'
        if (-not (Test-Path $vanSrc)) {
            $vanSrc = Join-Path $rootDir 'CvGameCore_Expansion2.dll'
        }
        $vanDst = Join-Path $SteamCiv5Dir 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll'
        $vanBak = Join-Path $backupDir 'CvGameCore_Expansion2.vanilla.orig'
        if ((Test-Path $vanSrc) -and (Test-Path $vanDst)) {
            if (-not (Test-Path $vanBak) -and (-not (Test-Path ($vanDst + '.stock.bak')))) {
                Copy-Item $vanDst $vanBak -Force
            }
            Copy-Item $vanSrc $vanDst -Force
        }
    }

    Start-Process 'steam://rungameid/8930'
}

# Wait up to 3 minutes for CivilizationV_DX11.exe to start
$proc = $null
for ($i = 0; $i -lt 90; $i++) {
    $proc = Get-Process -Name CivilizationV_DX11, CivilizationV -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($proc) { break }
    Start-Sleep -Seconds 2
}
if (-not $proc) { exit 0 }

# Keep Civ 5 pinned to P-cores + AboveNormal priority until the game exits
$maskPtr = if ($PcoreMask -gt 0) { [IntPtr]::new([int64]$PcoreMask) } else { [IntPtr]::Zero }
while ($true) {
    $proc = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
    if (-not $proc) { break }
    try {
        if ($PcoreMask -gt 0 -and $proc.ProcessorAffinity.ToInt64() -ne [int64]$PcoreMask) {
            $proc.ProcessorAffinity = $maskPtr
        }
        if ($proc.PriorityClass.ToString() -ne 'AboveNormal') {
            $proc.PriorityClass = 'AboveNormal'
        }
    } catch {}
    Start-Sleep -Seconds 10
}
