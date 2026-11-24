@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Investigate.ps1" %*
exit /b %ERRORLEVEL%
