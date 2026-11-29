@echo off
setlocal
title Civilization V (BNW) Performance Optimizer - Uninstaller
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\uninstall.ps1"
pause
