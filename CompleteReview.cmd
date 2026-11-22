@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0CompleteReview.ps1" %*
exit /b %ERRORLEVEL%
