@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0ReviewPR.ps1" %*
exit /b %ERRORLEVEL%
