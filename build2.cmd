@echo off
setlocal
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0build2.ps1" %*
exit /b %ERRORLEVEL%
