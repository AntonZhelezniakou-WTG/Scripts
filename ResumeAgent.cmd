@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0ResumeAgent.ps1" %*
exit /b %ERRORLEVEL%
