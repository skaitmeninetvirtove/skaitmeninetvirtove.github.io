@echo off
chcp 65001 >nul
title Interneto diagnostika
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Interneto-Diagnostika.ps1"
echo.
pause
