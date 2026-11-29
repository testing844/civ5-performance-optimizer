<#
.SYNOPSIS
    Applies verified Civilization V performance and telemetry INI optimizations.
    Automatically backs up original INI files before making any edits.
.NOTES
    Close Civilization V before running so the game does not overwrite INI files on exit.
#>
[CmdletBinding()]
param(
    [string]$Civ5DocumentsDir = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) "My Games\Sid Meier's Civilization 5"),
    [string]$BackupDir = (Join-Path (Split-Path $PSScriptRoot -Parent) 'backups')
)

$ErrorActionPreference = 'Stop'

if (Get-Process -Name CivilizationV_DX11, CivilizationV -ErrorAction SilentlyContinue) {
    Write-Warning "Civilization V is currently running. Close the game first so it does not overwrite INI changes on exit."
    exit 1
}

if (-not (Test-Path $Civ5DocumentsDir)) {
    Write-Error "Could not find Civ 5 Documents directory: $Civ5DocumentsDir"
    exit 1
}

New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null

function Set-IniKey {
    param([string]$Path, [string]$Key, [string]$Value)
    if (-not (Test-Path $Path)) { return }
    $txt = Get-Content -Raw $Path
    $pattern = "(?m)^(\s*" + [regex]::Escape($Key) + "\s*=\s*)[^\r\n]*"
    if ($txt -match $pattern) {
        $txt = [regex]::Replace($txt, $pattern, "`${1}$Value")
        Set-Content -Path $Path -Value $txt -NoNewline
        Write-Output ("  {0}: {1} = {2}" -f (Split-Path $Path -Leaf), $Key, $Value)
    }
}

foreach ($f in @('config.ini', 'UserSettings.ini', 'GraphicsSettingsDX11.ini')) {
    $src = Join-Path $Civ5DocumentsDir $f
    $dst = Join-Path $BackupDir ($f + '.orig')
    if ((Test-Path $src) -and (-not (Test-Path $dst))) {
        Copy-Item $src $dst
    }
}

Write-Output "Applying Civilization V INI optimizations..."

# config.ini: async D3D11 submission, 4-thread JobManager cap (prevents worker contention on hybrid CPUs),
# dedicated GameCore thread, and optional AI performance logging.
$cfg = Join-Path $Civ5DocumentsDir 'config.ini'
Set-IniKey $cfg 'ThreadedExecute' '1'
Set-IniKey $cfg 'MaxSimultaneousThreads' '4'
Set-IniKey $cfg 'EnableGameCoreThreading' '1'
Set-IniKey $cfg 'GameCoreThreadingUsesJobManager' '0'
Set-IniKey $cfg 'LoggingEnabled' '1'
Set-IniKey $cfg 'AIPerfLog' '1'

# UserSettings.ini: skip intro video, disable Tutorial hooks, enable Quick Combat & Quick Movement,
# disable QuickSelectionAdvance to prevent accidental unit misclicks.
$us = Join-Path $Civ5DocumentsDir 'UserSettings.ini'
Set-IniKey $us 'SkipIntroVideo' '1'
Set-IniKey $us 'TutorialLevel' '-1'
Set-IniKey $us 'SinglePlayerQuickCombatEnabled' '1'
Set-IniKey $us 'SinglePlayerQuickMovementEnabled' '1'
Set-IniKey $us 'QuickSelectionAdvance' '0'
Set-IniKey $us 'TurnsBetweenAutosave' '5'

# GraphicsSettingsDX11.ini:
# - WaitForVSync = 0: CvGameCore ticks per frame on stock/UI boundaries; 60Hz VSync adds seconds of idle sleep per turn.
# - MaxResidentScenes = 4: caps cached 3D leaderheads to protect the 32-bit 4GB address space.
# - TerrainUseAdvancedGPU = 1: offloads terrain tessellation to GPU.
# - LeaderTextureBackgroundLoad = 0: prevents stock FJobManager worker thread crash during diplomacy leaderhead transitions.
$gfx = Join-Path $Civ5DocumentsDir 'GraphicsSettingsDX11.ini'
Set-IniKey $gfx 'WaitForVSync' '0'
Set-IniKey $gfx 'MaxResidentScenes' '4'
Set-IniKey $gfx 'TerrainUseAdvancedGPU' '1'
Set-IniKey $gfx 'LeaderTextureBackgroundLoad' '0'

Write-Output "Done! Original backups preserved in: $BackupDir"
