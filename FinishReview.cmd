@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0FinishReview.ps1" %*
exit /b %ERRORLEVEL%
