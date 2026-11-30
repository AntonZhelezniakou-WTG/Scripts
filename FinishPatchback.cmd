@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0FinishPatchback.ps1" %*
exit /b %ERRORLEVEL%
