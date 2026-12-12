@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0DefectCause.ps1" %*
exit /b %ERRORLEVEL%
