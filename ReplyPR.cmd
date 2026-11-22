@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0ReplyPR.ps1" %*
exit /b %ERRORLEVEL%
