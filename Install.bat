@echo off
setlocal
title Civilization V (BNW) Performance Optimizer - Installer
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ErrorActionPreference='Stop';" ^
  "$here = '%~dp0'.TrimEnd('\');" ^
  "$dllSrc = Join-Path $here 'CvGameCore_Expansion2.dll';" ^
  "if (-not (Test-Path $dllSrc)) { Write-Host 'No CvGameCore_Expansion2.dll next to Install.bat - download a prebuilt zip from GitHub Releases or build from source first.' -ForegroundColor Yellow; $ansIni = Read-Host 'Apply INI optimizations only? [Y/n]'; if ($ansIni -eq '' -or $ansIni -match '^[Yy]') { & (Join-Path $here 'scripts\apply_ini_optimizations.ps1') }; pause; exit 0 }" ^
  "if (Get-Process -Name CivilizationV_DX11,CivilizationV -ErrorAction SilentlyContinue) { Write-Warning 'Please close Civilization V first, then re-run Install.bat.'; pause; exit 1 }" ^
  "function Find-Civ5Dir {" ^
  "  $cands = @(\"C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization V\", \"C:\Program Files\Steam\steamapps\common\Sid Meier's Civilization V\");" ^
  "  $sp = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath;" ^
  "  if ($sp) {" ^
  "    $sp = $sp -replace '/','\';" ^
  "    $cands += Join-Path $sp \"steamapps\common\Sid Meier's Civilization V\";" ^
  "    $vdf = Join-Path $sp 'steamapps\libraryfolders.vdf';" ^
  "    if (Test-Path $vdf) {" ^
  "      foreach ($m in [regex]::Matches((Get-Content -Raw $vdf), '\"path\"\s+\"([^\"]+)\"')) {" ^
  "        $lib = $m.Groups[1].Value -replace '\\\\','\';" ^
  "        $cands += Join-Path $lib \"steamapps\common\Sid Meier's Civilization V\";" ^
  "      }" ^
  "    }" ^
  "  }" ^
  "  foreach ($c in ($cands | Select-Object -Unique)) {" ^
  "    if (Test-Path (Join-Path $c 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll')) { return $c }" ^
  "  }" ^
  "  return $null" ^
  "}" ^
  "$civDir = Find-Civ5Dir;" ^
  "if (-not $civDir) {" ^
  "  Write-Host 'Could not auto-detect Civilization V install folder.';" ^
  "  $civDir = (Read-Host \"Paste full path to your 'Sid Meier''s Civilization V' folder\").Trim('\"');" ^
  "}" ^
  "$dst = Join-Path $civDir 'Assets\DLC\Expansion2\CvGameCore_Expansion2.dll';" ^
  "if (-not (Test-Path $dst)) { Write-Error \"Could not find $dst (Brave New World required).\"; pause; exit 1 }" ^
  "$bak = $dst + '.stock.bak';" ^
  "if (-not (Test-Path $bak)) { Copy-Item $dst $bak -Force; Write-Host \"Backed up stock DLL to: $bak\" }" ^
  "Copy-Item $dllSrc $dst -Force;" ^
  "Write-Host \"Installed optimized CvGameCore_Expansion2.dll to: $dst\" -ForegroundColor Green;" ^
  "$ans = Read-Host 'Also apply recommended Civ V INI tweaks (WaitForVSync=0, crash guard, Quick Combat/Movement)? [Y/n]';" ^
  "if ($ans -eq '' -or $ans -match '^[Yy]') {" ^
  "  $ini = Join-Path $here 'scripts\apply_ini_optimizations.ps1';" ^
  "  if (Test-Path $ini) { & $ini }" ^
  "}" ^
  "Write-Host ''; Write-Host 'Done! Launch Civ V normally through Steam (or use scripts\launch_civ5_optimized.ps1).' -ForegroundColor Cyan;" ^
  "Write-Host 'To revert anytime, run Uninstall.bat (or verify game files in Steam).' -ForegroundColor Gray;"
pause
