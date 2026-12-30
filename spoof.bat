@echo off
setlocal
cd /d "%~dp0"
net session >nul 2>nul || (powershell -NoProfile -Command "Start-Process '%~f0' -Verb RunAs" & exit /b)
if not exist "out\spoof.exe" (echo run build.bat first & pause & exit /b 1)
pushd out
spoof.exe
popd
echo.
echo Reboot before launching ROB RUN.
pause