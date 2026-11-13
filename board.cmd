@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0board.ps1" %*
exit /b %ERRORLEVEL%
