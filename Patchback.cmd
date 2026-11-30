@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Patchback.ps1" %*
exit /b %ERRORLEVEL%
