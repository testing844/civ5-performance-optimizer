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
    [string]$SteamCiv5Dir = "C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization V",
    [switch]$SkipStaging
)

$ErrorActionPreference = 'SilentlyContinue'
$rootDir = Split-Path $PSScriptRoot -Parent
$backupDir = Join-Path $rootDir 'backups'
$iniScript = Join-Path $PSScriptRoot 'apply_ini_optimizations.ps1'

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

        # Stage user-built Vanilla BNW CvGameCore_Expansion2.dll if present
        $vanSrc = Join-Path $rootDir 'vanilla_bnw\CvGameCore_Expansion2.dll'
        $vanDst = Join-Path $SteamCiv5Dir 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll'
        $vanBak = Join-Path $backupDir 'CvGameCore_Expansion2.vanilla.orig'
        if (Test-Path $vanSrc) {
            if (-not (Test-Path $vanBak) -and (Test-Path $vanDst)) { Copy-Item $vanDst $vanBak -Force }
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
