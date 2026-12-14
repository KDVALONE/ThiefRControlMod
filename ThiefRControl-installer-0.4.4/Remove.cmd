@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1" -Action Remove %*
if errorlevel 1 echo Removal failed. Read the message above.
pause
