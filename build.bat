@echo off
setlocal EnableExtensions EnableDelayedExpansion
pushd "%~dp0"
set "CFG=Release"
set "BUILD=build"
set "OUT=out"
set "CLEAN=0"
:args
if "%~1"=="" goto :args_done
if /i "%~1"=="--clean" set "CLEAN=1"
if /i "%~1"=="--debug" set "CFG=Debug"
shift
goto :args
:args_done

where cmake >nul 2>nul || (echo [X] cmake missing: winget install Kitware.CMake -e & goto :fail)
where git >nul 2>nul || (echo [X] git missing: winget install Git.Git -e & goto :fail)

set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "!VSWHERE!" (echo [X] Visual Studio / Build Tools not installed & goto :fail)
set "VSINSTALL="
for /f "usebackq delims=" %%i in (`"!VSWHERE!" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSINSTALL=%%i"
if not defined VSINSTALL (echo [X] no x64 MSVC toolset - add "Desktop development with C++" & goto :fail)
call "!VSINSTALL!\VC\Auxiliary\Build\vcvars64.bat" >nul 2>nul || goto :fail

if "%CLEAN%"=="1" if exist "%BUILD%" rmdir /s /q "%BUILD%"
if not exist "%BUILD%" mkdir "%BUILD%"

echo [1/3] configure
cmake -S . -B "%BUILD%" -G "Visual Studio 18 2026" -A x64 -DCMAKE_BUILD_TYPE=%CFG% || goto :fail
echo [2/3] compile
cmake --build "%BUILD%" --config %CFG% --parallel || goto :fail
echo [3/3] stage
if not exist "%OUT%" mkdir "%OUT%"
for %%t in (robrun.exe dump.exe spoof.exe) do if exist "%BUILD%\%CFG%\%%t" copy /y "%BUILD%\%CFG%\%%t" "%OUT%\%%t" >nul
if exist "offsets.json" copy /y "offsets.json" "%OUT%\offsets.json" >nul
if exist "profile.json" if not exist "%OUT%\profile.json" copy /y "profile.json" "%OUT%\profile.json" >nul
echo.
echo OK -^> %OUT%\
popd
exit /b 0
:fail
echo BUILD FAILED
popd
exit /b 1