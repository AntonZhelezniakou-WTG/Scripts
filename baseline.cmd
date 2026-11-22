@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0baseline.ps1" %*
exit /b %ERRORLEVEL%
