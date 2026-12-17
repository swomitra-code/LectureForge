@echo off
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Install-Faculty.ps1"
if errorlevel 1 echo Installation failed. Read the error above and contact your support contact.
pause
