@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0GetAspectTaskPR.ps1" %*
exit /b %ERRORLEVEL%
