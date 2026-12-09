@echo off
setlocal
where pwsh >nul 2>nul
if errorlevel 1 goto devkit_powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0devkit.ps1" %*
exit /b %errorlevel%
:devkit_powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0devkit.ps1" %*
exit /b %errorlevel%
