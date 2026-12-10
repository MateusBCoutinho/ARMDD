@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0parte2\tools\Run.ps1" %*
exit /b %errorlevel%
