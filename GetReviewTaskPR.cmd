@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0GetReviewTaskPR.ps1" %*
exit /b %ERRORLEVEL%
