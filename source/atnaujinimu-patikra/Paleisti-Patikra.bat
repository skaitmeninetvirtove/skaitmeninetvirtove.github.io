@echo off
chcp 65001 >nul
title Atnaujinimu patikra
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Patikrinti-Atnaujinimus.ps1"
echo.
pause
