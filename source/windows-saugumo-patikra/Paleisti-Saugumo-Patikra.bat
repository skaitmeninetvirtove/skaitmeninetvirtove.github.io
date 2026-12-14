@echo off
chcp 65001 >nul
title Windows saugumo patikra
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Saugumo-Patikra.ps1"
echo.
pause
