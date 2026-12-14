@echo off
chcp 65001 >nul
title Kompiuterio aprasas
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Kompiuterio-Aprasas.ps1"
echo.
pause
