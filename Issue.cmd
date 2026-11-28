@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Issue.ps1" %*
exit /b %ERRORLEVEL%
