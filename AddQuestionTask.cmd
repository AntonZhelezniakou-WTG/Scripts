@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0AddQuestionTask.ps1" %*
exit /b %ERRORLEVEL%
