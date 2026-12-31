@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-StudioDisplayManager.ps1" -OpenPanel
if not "%errorlevel%"=="0" pause
