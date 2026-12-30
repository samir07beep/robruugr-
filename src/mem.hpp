#pragma once
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <tlhelp32.h>
#include <psapi.h>
#pragma comment(lib, "psapi")
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace mem {

inline HANDLE    g_h{};
inline uintptr_t g_base{};
inline size_t    g_size{};
inline DWORD     g_pid{};
inline bool      g_writable{};

inline DWORD pid_by_name(const wchar_t* exe) {
    HANDLE s = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    DWORD out = 0;

    if (s != INVALID_HANDLE_VALUE) {
        PROCESSENTRY32W pe{ sizeof(pe) };
        for (BOOL ok = Process32FirstW(s, &pe); ok; ok = Process32NextW(s, &pe)) {
            if (!_wcsicmp(pe.szExeFile, exe)) { out = pe.th32ProcessID; break; }
            wchar_t bare[MAX_PATH]{};
            wcsncpy_s(bare, pe.szExeFile, _TRUNCATE);
            wchar_t* dot = wcsrchr(bare, L'.');
            if (dot) *dot = 0;
            if (!_wcsicmp(bare, exe)) { out = pe.th32ProcessID; break; }
        }
        CloseHandle(s);
    }

    if (out) return out;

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

    g_pid = pid_by_name(exe);
    if (!g_pid) return false;

    g_h = OpenProcess(PROCESS_VM_READ | PROCESS_VM_WRITE | PROCESS_VM_OPERATION |
                      PROCESS_QUERY_INFORMATION, FALSE, g_pid);
    if (g_h) g_writable = true;
    else {
        g_h = OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_INFORMATION, FALSE, g_pid);
        if (!g_h) g_h = OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_LIMITED_INFORMATION, FALSE, g_pid);
    }
    if (!g_h) return false;

    for (int attempt = 0; attempt < 6 && !g_base; ++attempt) {
        HANDLE s = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE | TH32CS_SNAPMODULE32, g_pid);
        if (s != INVALID_HANDLE_VALUE) {
            MODULEENTRY32W me{ sizeof(me) };
            for (BOOL ok = Module32FirstW(s, &me); ok; ok = Module32NextW(s, &me)) {
                size_t pl = wcslen(me.szExePath), el = wcslen(exe);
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

    if (!g_base) {
        HMODULE modules[1024]{};
        DWORD needed = 0;
        if (EnumProcessModules(g_h, modules, sizeof(modules), &needed)) {
            DWORD count = needed / sizeof(HMODULE);
            if (count > 1024) count = 1024;
            for (DWORD i = 0; i < count; ++i) {
                MODULEINFO mi{};
                if (!GetModuleInformation(g_h, modules[i], &mi, sizeof(mi))) continue;
                wchar_t path[MAX_PATH]{};
                DWORD len = GetModuleFileNameExW(g_h, modules[i], path, MAX_PATH);
                bool match = (i == 0);
                if (len) {
                    size_t el = wcslen(exe);
                    if (len >= el) match = !_wcsicmp(path + len - el, exe);
                }
                if (match) { g_base = (uintptr_t)mi.lpBaseOfDll; g_size = mi.SizeOfImage; break; }
            }
        }
    }

    return true;   // base is optional for the IL2CPP backend
}

inline bool ensure_write() {
    if (g_writable) return true;
    HANDLE h = OpenProcess(PROCESS_VM_READ | PROCESS_VM_WRITE |
                           PROCESS_VM_OPERATION | PROCESS_QUERY_INFORMATION, FALSE, g_pid);
    if (!h) return false;
    HANDLE old = g_h;
    g_h = h;
    g_writable = true;
    if (old) CloseHandle(old);
    return true;
}

template <class T> inline T read(uintptr_t a) {
    T v{};
    if (a && g_h) ReadProcessMemory(g_h, (void*)a, &v, sizeof(T), nullptr);
    return v;
}

template <class T> inline bool write(uintptr_t a, T v) {
    if (!a || !ensure_write()) return false;
    T cur{};
    ReadProcessMemory(g_h, (void*)a, &cur, sizeof(T), nullptr);
    if (!memcmp(&cur, &v, sizeof(T))) return true;
    return WriteProcessMemory(g_h, (void*)a, &v, sizeof(T), nullptr);
}

inline std::vector<uint8_t> read_buf(uintptr_t a, size_t n) {
    std::vector<uint8_t> b(n);
    ReadProcessMemory(g_h, (void*)a, b.data(), n, nullptr);
    return b;
}

inline uintptr_t scan(const char* pat, size_t max_hits = 1) {
    std::vector<uint8_t> bytes, mask;
    for (const char* p = pat; *p;) {
        if (*p == ' ') { ++p; continue; }
        if (*p == '?') { bytes.push_back(0); mask.push_back(0); while (*p && *p != ' ') ++p; }
        else { bytes.push_back((uint8_t)strtoul(std::string(p, 2).c_str(), nullptr, 16)); mask.push_back(1); p += 2; }
    }
    if (bytes.empty() || !g_base) return 0;
    auto img = read_buf(g_base, g_size);
    for (size_t i = 0; i + bytes.size() < img.size(); ++i) {
        bool ok = true;
        for (size_t j = 0; j < bytes.size(); ++j)
            if (mask[j] && img[i + j] != bytes[j]) { ok = false; break; }
        if (!ok) continue;
        if (img[i] == 0x48 && (img[i + 1] == 0x8B || img[i + 1] == 0x8D)) {
            int32_t rel{};
            memcpy(&rel, &img[i + 3], 4);
            return g_base + i + 7 + rel;
        }
        if (--max_hits == 0) return g_base + i;
    }
    return 0;
}

inline void detach() { if (g_h) CloseHandle(g_h); g_h = nullptr; }
}
