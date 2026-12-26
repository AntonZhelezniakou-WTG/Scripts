@echo off
rem Refresh the MCP sign-ins and the edi CLI sign-in without running the AI CLI updates.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0login-a.ps1"
exit /b %ERRORLEVEL%
