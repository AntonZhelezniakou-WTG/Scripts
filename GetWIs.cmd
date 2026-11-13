@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0GetWIs.ps1" %*
exit /b %ERRORLEVEL%
