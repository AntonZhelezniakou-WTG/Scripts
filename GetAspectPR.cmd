@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0GetAspectPR.ps1" %*
exit /b %ERRORLEVEL%
