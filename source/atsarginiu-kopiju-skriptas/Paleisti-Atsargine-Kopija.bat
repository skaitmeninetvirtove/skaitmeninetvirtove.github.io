@echo off
chcp 65001 >nul
title Atsarginiu kopiju skriptas
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Atsargines-Kopijos.ps1"
echo.
pause
