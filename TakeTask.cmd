@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0TakeTask.ps1" %*
exit /b %ERRORLEVEL%
