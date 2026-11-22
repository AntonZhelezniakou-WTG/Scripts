@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0GetContext.ps1" %*
exit /b %ERRORLEVEL%
