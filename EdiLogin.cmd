@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0EdiLogin.ps1" %*
exit /b %ERRORLEVEL%
