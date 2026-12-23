@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
title 通用后台管理系统 - 启动
powershell.exe -NoLogo -NoProfile -File "%~dp0scripts\start.ps1"
set "result=%errorlevel%"
if /i not "%~1"=="--no-pause" pause
exit /b %result%
