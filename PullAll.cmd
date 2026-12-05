@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0PullAll.ps1" %*
exit /b %ERRORLEVEL%
