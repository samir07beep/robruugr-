@echo off
setlocal
set "ROOT=%~dp0"
set "RR_SELF=%~f0"

powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:RR_SELF); iex $s.Substring($s.LastIndexOf('#PSSTART'))"

if errorlevel 1 (
    echo.
    echo Build repair failed - scroll up for the first error.
    pause
    exit /b 1
)

echo.
echo Build completed successfully.
pause
exit /b 0

#PSSTART
$ErrorActionPreference = 'Stop'
$root = $env:ROOT

$vswhere = Join-Path ${env:ProgramFiles(x86)} `
    'Microsoft Visual Studio\Installer\vswhere.exe'

if (-not (Test-Path $vswhere)) {
    throw 'Visual Studio Installer vswhere.exe was not found'
}

$vsVersion = & $vswhere `
    -latest `
    -products * `
    -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
    -property installationVersion |
    Select-Object -First 1

if (-not $vsVersion) {
    throw 'No Visual Studio installation with the x64 C++ toolset was found'
}

$major = ($vsVersion.Trim() -split '\.')[0]

switch ($major) {
    '18' { $generator = 'Visual Studio 18 2026' }
    '17' { $generator = 'Visual Studio 17 2022' }
    '16' { $generator = 'Visual Studio 16 2019' }
    default {
        throw "Unsupported Visual Studio major version: $major"
    }
}

Write-Host "Using CMake generator: $generator"

$pattern = '-G "Visual Studio [^"]+"'
$replacement = '-G "' + $generator + '"'

$targets = @(
    (Join-Path $root 'make_project.bat'),
    (Join-Path $root 'build.bat')
)

foreach ($target in $targets) {
    if (-not (Test-Path $target)) {
        throw "Missing build file: $target"
    }

    $text = [IO.File]::ReadAllText($target)
    $count = [regex]::Matches($text, $pattern).Count

    if ($count -eq 0) {
        throw "No Visual Studio CMake generator setting found in $target"
    }

    $text = [regex]::Replace($text, $pattern, $replacement)

    [IO.File]::WriteAllText(
        $target,
        $text,
        (New-Object Text.UTF8Encoding $false)
    )

    Write-Host "Updated: $target"
}

Write-Host 'Starting clean build...'
$builder = Join-Path $root 'build.bat'
& $builder --clean

if ($LASTEXITCODE -ne 0) {
    throw "build.bat failed with exit code $LASTEXITCODE"
}

# Restore the private lifetime activation after a successful build.
$out = Join-Path $root 'out'
if (-not (Test-Path $out)) {
    New-Item -ItemType Directory -Force -Path $out | Out-Null
}

[IO.File]::WriteAllText(
    (Join-Path $out 'robrun.exe.owner'),
    'ROBRUN-LIFETIME-71D4-9C2E',
    (New-Object Text.UTF8Encoding $false)
)

Write-Host ''
Write-Host 'Build and lifetime activation completed.'
Write-Host 'Share robrun.exe only, not robrun.exe.owner.'