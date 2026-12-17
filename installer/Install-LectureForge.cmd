@echo off
rem Launch the Windows setup window; do not leave a command prompt open.
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0Install-Faculty-Gui.ps1" %*
