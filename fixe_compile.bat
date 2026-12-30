@echo off
setlocal
set "ROOT=%~dp0"
set "RR_SELF=%~f0"

powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:RR_SELF); iex $s.Substring($s.LastIndexOf('#PSSTART'))"

if errorlevel 1 (
    echo.
    echo Attach repair or build failed.
    pause
    exit /b 1
)

echo.
echo Attach repair and build completed.
pause
exit /b 0

#PSSTART
$ErrorActionPreference = 'Stop'
$root = $env:ROOT

function Save-Text($path, $text) {
    [IO.File]::WriteAllText(
        $path,
        $text,
        (New-Object Text.UTF8Encoding $false)
    )
}

$newAttach = @'
inline DWORD find_pid(const wchar_t* exe) {
    HANDLE s = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    DWORD out = 0;

    if (s != INVALID_HANDLE_VALUE) {
        PROCESSENTRY32W pe{ sizeof(pe) };
        for (BOOL ok = Process32FirstW(s, &pe); ok; ok = Process32NextW(s, &pe)) {
            if (!_wcsicmp(pe.szExeFile, exe)) {
                out = pe.th32ProcessID;
                break;
            }
        }
        CloseHandle(s);
    }

    if (out) return out;

    // Fallback confirmed by the running game window.
    HWND game = FindWindowW(nullptr, L"ROB RUN");
    if (game) GetWindowThreadProcessId(game, &out);
    return out;
}

inline bool attach(const wchar_t* exe) {
    if (g_h) CloseHandle(g_h);
    g_h = nullptr;
    g_base = 0;
    g_size = 0;
    g_writable = false;

    g_pid = find_pid(exe);
    if (!g_pid) return false;

    g_h = OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_INFORMATION,
        FALSE, g_pid);

    if (!g_h) {
        g_h = OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_LIMITED_INFORMATION,
            FALSE, g_pid);
    }
    if (!g_h) return false;

    // Toolhelp can transiently fail while the game is starting.
    for (int attempt = 0; attempt < 6 && !g_base; ++attempt) {
        HANDLE s = CreateToolhelp32Snapshot(
            TH32CS_SNAPMODULE | TH32CS_SNAPMODULE32, g_pid);

        if (s != INVALID_HANDLE_VALUE) {
            MODULEENTRY32W me{ sizeof(me) };

            for (BOOL ok = Module32FirstW(s, &me); ok;
                ok = Module32NextW(s, &me)) {
                size_t pl = wcslen(me.szExePath);
                size_t el = wcslen(exe);

                if (pl >= el && !_wcsicmp(me.szExePath + pl - el, exe)) {
                    g_base = (uintptr_t)me.modBaseAddr;
                    g_size = me.modBaseSize;
                    break;
                }
            }
            CloseHandle(s);
        }

        if (!g_base) Sleep(50);
    }

    if (g_base) return true;

    // Fallback for restricted or unreliable Toolhelp snapshots.
    HMODULE modules[1024]{};
    DWORD needed = 0;

    if (EnumProcessModules(g_h, modules, sizeof(modules), &needed)) {
        DWORD count = needed / sizeof(HMODULE);
        if (count > 1024) count = 1024;

        for (DWORD i = 0; i < count; ++i) {
            MODULEINFO mi{};
            if (!GetModuleInformation(g_h, modules[i], &mi, sizeof(mi)))
                continue;

            wchar_t path[MAX_PATH]{};
            DWORD length = GetModuleFileNameExW(
                g_h, modules[i], path, MAX_PATH);

            bool match = (i == 0);
            if (length) {
                size_t el = wcslen(exe);
                if (length >= el)
                    match = !_wcsicmp(path + length - el, exe);
            }

            if (match) {
                g_base = (uintptr_t)mi.lpBaseOfDll;
                g_size = mi.SizeOfImage;
                break;
            }
        }
    }

    if (!g_base) {
        CloseHandle(g_h);
        g_h = nullptr;
        return false;
    }

    return true;
}

inline bool ensure_write() {
'@

$pattern = '(?s)inline DWORD find_pid\(const wchar_t\* exe\) \{.*?\r?\n\}\r?\n\r?\ninline bool ensure_write\(\) \{'

$targets = @(
    (Join-Path $root 'src\mem.hpp'),
    (Join-Path $root 'make_project.bat')
)

foreach ($path in $targets) {
    if (-not (Test-Path $path)) { throw "Missing $path" }
    $text = [IO.File]::ReadAllText($path)

    if (-not $text.Contains('#include <psapi.h>')) {
        $text = $text.Replace(
            '#include <tlhelp32.h>',
            "#include <tlhelp32.h>`n#include <psapi.h>`n#pragma comment(lib, `"psapi`")"
        )
    }

    if ($text.Contains('EnumProcessModules(g_h, modules')) {
        Save-Text $path $text
        continue
    }

    if (-not [regex]::IsMatch($text, $pattern)) {
        throw "Could not locate attach functions in $path"
    }

    $text = [regex]::Replace($text, $pattern, $newAttach)
    Save-Text $path $text
    Write-Host "Updated process attachment: $path"
}

Write-Host 'Rebuilding...'
$builder = Join-Path $root 'build.bat'
& $builder

if ($LASTEXITCODE -ne 0) {
    throw "build.bat failed with exit code $LASTEXITCODE"
}

# Preserve private lifetime activation.
$out = Join-Path $root 'out'
if (-not (Test-Path $out)) {
    New-Item -ItemType Directory -Force -Path $out | Out-Null
}

[IO.File]::WriteAllText(
    (Join-Path $out 'robrun.exe.owner'),
    'ROBRUN-LIFETIME-71D4-9C2E',
    (New-Object Text.UTF8Encoding $false)
)