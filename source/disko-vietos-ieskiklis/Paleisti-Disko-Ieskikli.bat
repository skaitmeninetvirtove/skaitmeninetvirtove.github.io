@echo off
chcp 65001 >nul
title Disko vietos ieskiklis
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Disko-Vietos-Ieskiklis.ps1"
echo.
pause
