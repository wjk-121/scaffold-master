@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion
rem 从其他目录启动也以本项目为准。检查结束留住窗口，方便双击的用户阅读结果。
cd /d "%~dp0" || exit /b 1
title 通用后台管理系统 - 环境检查
powershell.exe -NoLogo -NoProfile -File "%~dp0scripts\check-environment.ps1"
set "result=%errorlevel%"
if /i not "%~1"=="--no-pause" pause
exit /b %result%
