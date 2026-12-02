@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0UatDoc.ps1" %*
exit /b %ERRORLEVEL%
