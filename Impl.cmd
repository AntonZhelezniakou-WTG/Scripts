@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0Impl.ps1" %*
exit /b %ERRORLEVEL%