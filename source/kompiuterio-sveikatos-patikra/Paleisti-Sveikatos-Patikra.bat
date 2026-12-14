@echo off
chcp 65001 >nul
title Kompiuterio sveikatos patikra
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Kompiuterio-Sveikata.ps1"
echo.
pause
