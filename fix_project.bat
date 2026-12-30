@echo off
setlocal
set "ROOT=%~dp0"
set "RR_SELF=%~f0"

powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:RR_SELF); iex $s.Substring($s.LastIndexOf('#PSSTART'))"

if errorlevel 1 (
    echo.
    echo Repair or build failed - scroll up for the first error.
    pause
    exit /b 1
)

echo.
echo Repair, generation, build, and lifetime activation completed.
pause
exit /b 0

#PSSTART
$ErrorActionPreference = 'Stop'
$root = $env:ROOT
$generator = Join-Path $root 'make_project.bat'

if (-not (Test-Path $generator)) {
    throw 'make_project.bat was not found beside fix_project.bat'
}

$s = [IO.File]::ReadAllText($generator)

if (-not $s.Contains('function RR-Edit')) {
    throw 'The enhancement block is missing from make_project.bat'
}

# Fix 1: ACharacter_Mesh belongs to Offsets in sdk.hpp, not Config.
$badMeshPatch = @'
$t = RR-Edit $t 'uintptr_t ACharacter_Health{}, ACharacter_MaxHealth{}, ACharacter_bIsAiming{};' 'uintptr_t ACharacter_Health{}, ACharacter_MaxHealth{}, ACharacter_bIsAiming{}, ACharacter_Mesh{};'
'@

$goodMeshPatch = @'
$rrSdk = $files['src/sdk.hpp']
$rrSdk = RR-Edit $rrSdk 'uintptr_t ACharacter_Health{}, ACharacter_MaxHealth{}, ACharacter_bIsAiming{};' 'uintptr_t ACharacter_Health{}, ACharacter_MaxHealth{}, ACharacter_bIsAiming{}, ACharacter_Mesh{};'
$files['src/sdk.hpp'] = $rrSdk
'@

if ($s.Contains($badMeshPatch)) {
    $s = $s.Replace($badMeshPatch, $goodMeshPatch)
}

# Fix 2: remove the erroneous > from the world.hpp include match.
$badInclude = @'
#include "config.hpp">'
'@

$goodInclude = @'
#include "config.hpp"'
'@

if ($s.Contains($badInclude)) {
    $s = $s.Replace($badInclude, $goodInclude)
}

if ($s.Contains($badMeshPatch)) {
    throw 'Mesh patch repair did not apply'
}

if ($s.Contains($badInclude)) {
    throw 'Include patch repair did not apply'
}

[IO.File]::WriteAllText(
    $generator,
    $s,
    (New-Object Text.UTF8Encoding $false)
)

Write-Host 'Generator repaired. Regenerating enhanced source...'
& $generator

if ($LASTEXITCODE -ne 0) {
    throw "make_project.bat failed with exit code $LASTEXITCODE"
}

Write-Host 'Starting clean build...'
$builder = Join-Path $root 'build.bat'
& $builder --clean

if ($LASTEXITCODE -ne 0) {
    throw "build.bat failed with exit code $LASTEXITCODE"
}

# Private lifetime activation for this installation.
$out = Join-Path $root 'out'
if (-not (Test-Path $out)) {
    New-Item -ItemType Directory -Force -Path $out | Out-Null
}

$ownerFile = Join-Path $out 'robrun.exe.owner'
[IO.File]::WriteAllText(
    $ownerFile,
    'ROBRUN-LIFETIME-71D4-9C2E',
    (New-Object Text.UTF8Encoding $false)
)

Write-Host ''
Write-Host 'Lifetime owner activation installed.'
Write-Host 'Share robrun.exe only - do not share robrun.exe.owner.'