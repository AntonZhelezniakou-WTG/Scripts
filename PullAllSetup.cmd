@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0PullAllSetup.ps1" %*
exit /b %ERRORLEVEL%
