@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Stop-StudioDisplayManager.ps1"
if not "%errorlevel%"=="0" pause
