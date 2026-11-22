@echo off
setlocal

if "%~1"=="" (
    echo Usage: create ^<branch-name^>
    exit /b 1
)

rem cmd splits arguments at spaces, = , and ; which git allows in branch names (but spaces): a
rem second argument means the name was cut. Only quoted arguments are used here: comparing %*
rem with %1 would also catch a delimiter at the end of the name, but unquoted %* runs a ^& in an
rem unquoted name, and a quoted %* runs a & in a quoted one. So a name that ends in = , or ; must
rem be quoted, e.g. create "AEM/a="
if not "%~2"=="" (
    echo Error: give one branch name. Quote a name with = , or ; in it, e.g. create "AEM/a=b" >&2
    exit /b 1
)

git rev-parse --is-inside-work-tree >nul 2>&1
if errorlevel 1 (
    echo Error: not a git repository. >&2
    exit /b 1
)

rem "%CD%\." and not "%CD%": at a drive root %CD% ends with \, which would escape the quote
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0create.ps1" -WorkDir "%CD%\." -BranchName "%~1"
exit /b %ERRORLEVEL%