@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0OpenTaskPR.ps1" %*
exit /b %ERRORLEVEL%
