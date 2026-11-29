<#
.SYNOPSIS
    Restores original Civilization V INI files and any backed-up DLLs / DXVK files.
#>
[CmdletBinding()]
param(
    [string]$SteamCiv5Dir = "",
    [string]$Civ5DocumentsDir = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) "My Games\Sid Meier's Civilization 5"),
    [string]$BackupDir = (Join-Path (Split-Path $PSScriptRoot -Parent) 'backups'),
    [switch]$RemoveDxvk
)

$ErrorActionPreference = 'Stop'

if (Get-Process -Name CivilizationV_DX11, CivilizationV -ErrorAction SilentlyContinue) {
    Write-Warning "Close Civilization V before restoring files."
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

foreach ($f in @('config.ini', 'UserSettings.ini', 'GraphicsSettingsDX11.ini')) {
    $src = Join-Path $BackupDir ($f + '.orig')
    if (Test-Path $src) {
        Copy-Item $src (Join-Path $Civ5DocumentsDir $f) -Force
        Write-Output "Restored $f"
    }
}

$luaBak = Join-Path $BackupDir 'lua51_Win32.dll.orig'
if (Test-Path $luaBak) {
    Copy-Item $luaBak (Join-Path $SteamCiv5Dir 'lua51_Win32.dll') -Force
    Write-Output "Restored stock lua51_Win32.dll"
}

$vanBak = Join-Path $BackupDir 'CvGameCore_Expansion2.vanilla.orig'
if (Test-Path $vanBak) {
    Copy-Item $vanBak (Join-Path $SteamCiv5Dir 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll') -Force
    Write-Output "Restored stock Vanilla CvGameCore_Expansion2.dll"
}

if ($RemoveDxvk) {
    foreach ($dx in @('d3d11.dll', 'dxgi.dll', 'dxvk.conf')) {
        $p = Join-Path $SteamCiv5Dir $dx
        if (Test-Path $p) {
            Remove-Item $p -Force
            Write-Output "Removed optional DXVK file: $dx"
        }
    }
}

Write-Output "Restore complete."
