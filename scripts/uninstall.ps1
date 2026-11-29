<#
.SYNOPSIS
    Restores the backed-up stock Civilization V CvGameCore_Expansion2.dll and INI files.
#>
[CmdletBinding()]
param(
    [string]$Civ5Dir = ""
)

$ErrorActionPreference = 'Stop'

if (Get-Process -Name CivilizationV_DX11, CivilizationV -ErrorAction SilentlyContinue) {
    Write-Warning 'Please close Civilization V first, then re-run Uninstall.bat.'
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

if ($Civ5Dir -and (Test-Path $Civ5Dir)) {
    $dst = Join-Path $Civ5Dir 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll'
    $bak = $dst + '.stock.bak'
    if (Test-Path $bak) {
        Copy-Item -LiteralPath $bak -Destination $dst -Force
        Remove-Item -LiteralPath $bak -Force
        Write-Host 'Restored original stock CvGameCore_Expansion2.dll!' -ForegroundColor Green
    } else {
        Write-Host 'No .stock.bak found (use Steam Verify Integrity of Game Files if needed).'
    }
}

$rest = Join-Path $PSScriptRoot 'restore_originals.ps1'
if (Test-Path $rest) {
    if ($Civ5Dir) {
        & $rest -SteamCiv5Dir $Civ5Dir
    } else {
        & $rest
    }
}

Write-Host 'Uninstall complete.' -ForegroundColor Cyan
