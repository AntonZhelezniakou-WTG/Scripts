@echo off
setlocal EnableExtensions

rem cmd splits arguments at spaces, = , and ; which git allows in branch names (but spaces): a
rem second argument means the name was cut, and the first part could name another branch. A name
rem that ends in = , or ; must be quoted, e.g. branches "AEM/a=" (see create.cmd).
if not "%~2"=="" (
    echo Error: give one branch name. Quote a name with = , or ; in it, e.g. branches "AEM/a=b" >&2
    exit /b 1
)

git rev-parse --is-inside-work-tree >nul 2>&1
if errorlevel 1 (
    echo Error: not a git repository.
    pause
    exit /b 1
)

:: Resolve the .ps1 file next to this .cmd
set "PS1=%~dp0branches.ps1"

if not exist "%PS1%" (
    echo Error: branches.ps1 not found next to %~f0
    pause
    exit /b 1
)

rem "%CD%\." and not "%CD%": at a drive root %CD% ends with \, which would escape the quote
pwsh -NoProfile -ExecutionPolicy Bypass -File "%PS1%" -WorkDir "%CD%\." -Branch "%~1"

exit /b %ERRORLEVEL%
