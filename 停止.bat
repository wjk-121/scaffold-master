@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
title 通用后台管理系统 - 停止
powershell.exe -NoLogo -NoProfile -File "%~dp0scripts\stop.ps1"
set "result=%errorlevel%"
if /i not "%~1"=="--no-pause" pause
exit /b %result%
