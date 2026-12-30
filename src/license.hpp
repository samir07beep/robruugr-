#pragma once
#include "mem.hpp"
#include <string>
#include <ctime>

namespace rr_license {

inline bool owner() {
    wchar_t path[MAX_PATH]{};
    if (!GetModuleFileNameW(nullptr, path, MAX_PATH)) return false;
    std::wstring key_path = std::wstring(path) + L".owner";
    HANDLE h = CreateFileW(key_path.c_str(), GENERIC_READ, FILE_SHARE_READ,
        nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    char data[96]{};
    DWORD got = 0;
    ReadFile(h, data, sizeof(data) - 1, &got, nullptr);
    CloseHandle(h);
    return std::string(data, got).find("ROBRUN-LIFETIME-71D4-9C2E") != std::string::npos;
}

inline bool check() {
    if (owner()) return true;

    struct Trial { DWORD magic; long long first; long long last; };
    constexpr DWORD magic = 0x52544C31;
    constexpr long long trial_seconds = 24 * 60 * 60;
    long long now = (long long)std::time(nullptr);

    HKEY key{};
    DWORD disposition{};
    if (RegCreateKeyExA(HKEY_CURRENT_USER, "Software\\RobRun\\Licensing",
        0, nullptr, 0, KEY_READ | KEY_WRITE, nullptr, &key, &disposition))
        return false;

    Trial t{};
    DWORD size = sizeof(t), type = 0;
    LRESULT qr = RegQueryValueExA(key, "State", nullptr, &type, (BYTE*)&t, &size);

    if (qr || size != sizeof(t) || type != REG_BINARY || t.magic != magic) {
        t = Trial{ magic, now, now };
    }

    bool expired =
        t.first <= 0 || t.first > now + 300 ||
        t.last > now + 300 || now < t.first ||
        now - t.first > trial_seconds || now + 300 < t.last;

    if (expired) {
        RegCloseKey(key);
        MessageBoxA(nullptr, "Your 24-hour ROB RUN trial has expired.",
            "robrun license", MB_ICONERROR);
        return false;
    }

    t.last = now;
    RegSetValueExA(key, "State", 0, REG_BINARY, (const BYTE*)&t, sizeof(t));
    RegCloseKey(key);
    return true;
}
}