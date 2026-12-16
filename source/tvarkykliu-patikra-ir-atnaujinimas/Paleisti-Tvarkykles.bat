@echo off
chcp 65001 >nul
title Tvarkykliu patikra ir atnaujinimas
color 07
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tvarkykliu-Patikra-ir-Atnaujinimas.ps1"
echo.
pause
