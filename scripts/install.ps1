<#
.SYNOPSIS
    Installs the optimized Civilization V (BNW) CvGameCore_Expansion2.dll with automatic
    Steam library detection, stock DLL backup, SHA-256 verification, and optional INI tweaks.
#>
[CmdletBinding()]
param(
    [string]$Civ5Dir = "",
    [switch]$ApplyIni,
    [switch]$SkipIni
)

$ErrorActionPreference = 'Stop'
$rootDir = Split-Path $PSScriptRoot -Parent

# Clear Mark-of-the-Web (Zone.Identifier) on extracted files so Windows does not warn on helper scripts/DLL
try {
    Get-ChildItem -Path $rootDir -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
} catch {}

$dllSrc = Join-Path $rootDir 'CvGameCore_Expansion2.dll'
if (-not (Test-Path $dllSrc)) {
    Write-Error "Missing CvGameCore_Expansion2.dll next to Install.bat ($dllSrc)"
    exit 1
}

if (Get-Process -Name CivilizationV_DX11, CivilizationV -ErrorAction SilentlyContinue) {
    Write-Warning 'Please close Civilization V first, then re-run Install.bat.'
    exit 1
}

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
    $seen = @{}
    foreach ($c in $cands) {
        if (-not $c) { continue }
        $norm = $c.TrimEnd('\').ToLowerInvariant()
        if ($seen.ContainsKey($norm)) { continue }
        $seen[$norm] = $true
        if (Test-Path (Join-Path $c 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll')) {
            return $c
        }
    }
    return $null
}

if (-not $Civ5Dir) {
    $Civ5Dir = Find-Civ5Dir
}
if (-not $Civ5Dir) {
    Write-Host 'Could not auto-detect Civilization V install folder.'
    $Civ5Dir = (Read-Host "Paste full path to your 'Sid Meier''s Civilization V' folder").Trim('"').Trim("'")
}

$dst = Join-Path $Civ5Dir 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll'
if (-not (Test-Path $dst)) {
    Write-Error "Could not find $dst (Brave New World required)."
    exit 1
}

$bak = $dst + '.stock.bak'
if (-not (Test-Path $bak)) {
    Copy-Item -LiteralPath $dst -Destination $bak -Force
    Write-Host "Backed up stock DLL to: $bak"
} else {
    Write-Host "Existing stock backup preserved at: $bak"
}

Copy-Item -LiteralPath $dllSrc -Destination $dst -Force

$srcHash = (Get-FileHash -LiteralPath $dllSrc -Algorithm SHA256).Hash
$dstHash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash
if ($srcHash -ne $dstHash) {
    Write-Error "Verification failed: installed DLL hash ($dstHash) does not match source ($srcHash)."
    exit 1
}
Write-Host "Installed optimized CvGameCore_Expansion2.dll to: $dst" -ForegroundColor Green
Write-Host "Verified SHA-256: $dstHash" -ForegroundColor DarkGray

$doIni = $false
if ($ApplyIni) {
    $doIni = $true
} elseif ($SkipIni) {
    $doIni = $false
} else {
    $ans = Read-Host 'Also apply recommended Civ V INI tweaks (WaitForVSync=0, crash guard, Quick Combat/Movement)? [Y/n]'
    $doIni = ($ans -eq '' -or $ans -match '^[Yy]')
}

if ($doIni) {
    $ini = Join-Path $PSScriptRoot 'apply_ini_optimizations.ps1'
    if (Test-Path $ini) {
        & $ini
    }
}

Write-Host ''
Write-Host 'Done! Launch Civ V normally through Steam (or use scripts\launch_civ5_optimized.ps1).' -ForegroundColor Cyan
Write-Host 'To revert anytime, run Uninstall.bat (or verify game files in Steam).' -ForegroundColor Gray
