@echo off
setlocal
cd /d "%~dp0"

net session >nul 2>&1 || (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

set "RR_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:RR_SELF); iex $s.Substring($s.LastIndexOf('#PSSTART'))"

if errorlevel 1 (
    echo.
    echo Probe failed.
    pause
    exit /b 1
)

pause
exit /b 0

#PSSTART
$ErrorActionPreference = 'Stop'
$report = Join-Path $env:USERPROFILE 'Desktop\rob_access.txt'
$out = [System.Collections.Generic.List[string]]::new()

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class RrProbe {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr OpenProcess(uint access, bool inherit, int pid);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr handle);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool QueryFullProcessImageName(
        IntPtr handle, uint flags, StringBuilder name, ref uint size);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr CreateToolhelp32Snapshot(uint flags, int pid);
}
"@

$out.Add("ROB RUN ACCESS PROBE")
$out.Add("")

$p = Get-Process -Name 'ROB RUN' -ErrorAction SilentlyContinue
if (-not $p) {
    $out.Add("PROCESS NOT RUNNING")
}
else {
    $procId = $p.Id
    $out.Add("PID: $procId")

    try {
        $cim = Get-CimInstance Win32_Process -Filter "ProcessId=$procId"
        $out.Add("CIM executable path: $($cim.ExecutablePath)")
        $out.Add("CIM command line: $($cim.CommandLine)")
    }
    catch {
        $out.Add("CIM error: $($_.Exception.Message)")
    }

    $tests = @(
        @{ Name = 'QUERY_LIMITED_INFORMATION'; Access = 0x1000 },
        @{ Name = 'VM_READ + QUERY_LIMITED'; Access = 0x1010 },
        @{ Name = 'VM_READ + QUERY_INFORMATION'; Access = 0x0410 },
        @{ Name = 'VM_READ + VM_WRITE + QUERY_INFORMATION'; Access = 0x0438 }
    )

    foreach ($test in $tests) {
        $handle = [RrProbe]::OpenProcess($test.Access, $false, $procId)

        if ($handle -eq [IntPtr]::Zero) {
            $errorCode = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
            $out.Add("$($test.Name): FAIL, Win32 error $errorCode")
        }
        else {
            $out.Add("$($test.Name): SUCCESS")

            $buffer = [Text.StringBuilder]::new(32768)
            [uint32]$size = 32768

            if ([RrProbe]::QueryFullProcessImageName(
                $handle, 0, $buffer, [ref]$size)) {
                $out.Add("  Image path: $buffer")
            }
            else {
                $out.Add("  Image query error: $(
                    [Runtime.InteropServices.Marshal]::GetLastWin32Error())")
            }

            [RrProbe]::CloseHandle($handle) | Out-Null
        }
    }

    $snapshot = [RrProbe]::CreateToolhelp32Snapshot(0x18, $procId)
    if ($snapshot -eq [IntPtr]::new(-1)) {
        $errorCode = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        $out.Add("Toolhelp module snapshot: FAIL, Win32 error $errorCode")
    }
    else {
        $out.Add("Toolhelp module snapshot: SUCCESS")
        [RrProbe]::CloseHandle($snapshot) | Out-Null
    }
}

$out | Set-Content -Path $report -Encoding UTF8
Start-Process notepad.exe $report