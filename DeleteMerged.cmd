@echo off
setlocal EnableExtensions

git rev-parse --is-inside-work-tree >nul 2>&1
if errorlevel 1 (
    echo Error: not a git repository.
    exit /b 1
)

rem "%CD%\." and not "%CD%": at a drive root %CD% ends with \, which would escape the quote
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0DeleteMerged.ps1" -WorkDir "%CD%\." %*
exit /b %ERRORLEVEL%