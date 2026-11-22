@echo off
setlocal

git rev-parse --is-inside-work-tree >nul 2>&1
if errorlevel 1 (
    echo Error: not a git repository. >&2
    exit /b 1
)

rem pump [<base>] [-Force] [-WhatIf] [-Rescan] [-IncludeDependents]
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0pump.ps1" -WorkDir "%CD%" %*
exit /b %ERRORLEVEL%
