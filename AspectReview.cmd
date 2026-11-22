@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0AspectReview.ps1" %*
exit /b %ERRORLEVEL%
