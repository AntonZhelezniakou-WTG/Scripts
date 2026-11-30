@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0FinishAnswers.ps1" %*
exit /b %ERRORLEVEL%
