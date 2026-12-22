@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion
set "mode="
if /i "%~1"=="--preview" set "mode=-PreviewOnly"
if /i "%~1"=="--check" set "mode=-CheckOnly"
if not "%~2"=="" goto usage
if not "%~1"=="" if not defined mode goto usage
powershell.exe -NoLogo -NoProfile -File "%~dp0scripts\initialize.ps1" %mode%
set "result=%errorlevel%"
if not defined mode pause
exit /b %result%

:usage
powershell.exe -NoLogo -NoProfile -File "%~dp0scripts\initialize.ps1" -Usage
exit /b 1
