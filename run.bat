@echo off
setlocal
cd /d "%~dp0"
net session >nul 2>nul || (powershell -NoProfile -Command "Start-Process '%~f0' -Verb RunAs" & exit /b)
if not exist "out\robrun.exe" (echo run build.bat first & pause & exit /b 1)
pushd out
start "" robrun.exe
popd
echo launched - Insert opens the menu. Attach after you spawn.
timeout /t 5 >nul