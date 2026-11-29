<#
.SYNOPSIS
    Restores all original Civilization V files backed up by Install.bat,
    apply_ini_optimizations.ps1, or launch_civ5_optimized.ps1.
.DESCRIPTION
    Auto-detects your Steam Civilization V installation across all Steam library
    folders and restores:
      - Original CvGameCore_Expansion2.dll (from .stock.bak or backups\CvGameCore_Expansion2.vanilla.orig)
      - Original lua51_Win32.dll (if backed up in backups\lua51_Win32.dll.orig)
      - Original config.ini, UserSettings.ini, and GraphicsSettingsDX11.ini (from backups\*.orig)
      - Optional DXVK drop-in files (d3d11.dll, dxgi.dll, dxvk.conf) if -RemoveDxvk is specified
#>
[CmdletBinding()]
param(
    [string]$SteamCiv5Dir = '',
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
    foreach ($c in ($cands | Select-Object -Unique)) {
        if (Test-Path (Join-Path $c 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll')) {
            return $c
        }
    }
    return $null
}

if (-not $SteamCiv5Dir) {
    $SteamCiv5Dir = Find-Civ5Dir
}

$restoredCount = 0

# 1. Restore original INI files
foreach ($f in @('config.ini', 'UserSettings.ini', 'GraphicsSettingsDX11.ini')) {
    $src = Join-Path $BackupDir ($f + '.orig')
    if (Test-Path $src) {
        Copy-Item $src (Join-Path $Civ5DocumentsDir $f) -Force
        Write-Host "Restored $f" -ForegroundColor Green
        $restoredCount++
    }
}

# 2. Restore original DLLs in Steam Civ V folder
if ($SteamCiv5Dir -and (Test-Path $SteamCiv5Dir)) {
    $vanDst = Join-Path $SteamCiv5Dir 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll'
    $stockBak = $vanDst + '.stock.bak'
    $folderBak = Join-Path $BackupDir 'CvGameCore_Expansion2.vanilla.orig'

    if (Test-Path $stockBak) {
        Copy-Item $stockBak $vanDst -Force
        Remove-Item $stockBak -Force
        Write-Host "Restored stock CvGameCore_Expansion2.dll (from .stock.bak)" -ForegroundColor Green
        $restoredCount++
    } elseif (Test-Path $folderBak) {
        Copy-Item $folderBak $vanDst -Force
        Write-Host "Restored stock CvGameCore_Expansion2.dll (from backups\)" -ForegroundColor Green
        $restoredCount++
    }

    $luaBak = Join-Path $BackupDir 'lua51_Win32.dll.orig'
    if (Test-Path $luaBak) {
        Copy-Item $luaBak (Join-Path $SteamCiv5Dir 'lua51_Win32.dll') -Force
        Write-Host "Restored stock lua51_Win32.dll" -ForegroundColor Green
        $restoredCount++
    }

    if ($RemoveDxvk) {
        foreach ($dx in @('d3d11.dll', 'dxgi.dll', 'dxvk.conf')) {
            $p = Join-Path $SteamCiv5Dir $dx
            if (Test-Path $p) {
                Remove-Item $p -Force
                Write-Host "Removed optional DXVK file: $dx" -ForegroundColor Yellow
                $restoredCount++
            }
        }
    }
} else {
    Write-Warning "Could not auto-detect Steam Civ V install directory. Pass -SteamCiv5Dir '<path>' or use Steam -> Verify integrity of game files."
}

if ($restoredCount -eq 0) {
    Write-Host "No backup files were found to restore. If you previously deleted backups, use Steam -> Properties -> Installed Files -> Verify integrity of game files." -ForegroundColor Yellow
} else {
    Write-Host "Restore complete ($restoredCount item(s) restored)." -ForegroundColor Cyan
}
