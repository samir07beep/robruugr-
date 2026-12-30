#include <winsock2.h>
#include <windows.h>
#include <winioctl.h>
#include <ws2tcpip.h>
#include <shellapi.h>
#include <ShlObj.h>
#include <iphlpapi.h>
#include <cstdio>
#include <string>
#include <random>

static std::mt19937 rng{ std::random_device{}() };

static std::wstring guid() {
    wchar_t b[64];
    swprintf_s(b, L"{%08X-%04X-%04X-%04X-%012llX}", rng(), rng() & 0xFFFF,
        (rng() & 0x0FFF) | 0x4000, (rng() & 0x3FFF) | 0x8000,
        (unsigned long long)rng() % 0xFFFFFFFFFFFFull);
    return b;
}
static std::wstring rhex(int n) {
    std::wstring s;
    for (int i = 0; i < n; ++i) { wchar_t h[3]; swprintf_s(h, L"%02X", rng() & 0xFF); s += h; }
    return s;
}

static void reg_set(HKEY root, const wchar_t* path, const wchar_t* name, const std::wstring& v) {
    HKEY k;
    if (RegOpenKeyExW(root, path, 0, KEY_SET_VALUE, &k)) return;
    RegSetValueExW(k, name, 0, REG_SZ, (BYTE*)v.c_str(), (DWORD)((v.size() + 1) * 2));
    RegCloseKey(k);
}

struct VOLINFO { LARGE_INTEGER Serial; DWORD Flags; };

static void volume_serial() {
    HANDLE v = CreateFileW(L"\\\\.\\C:", GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
        0, OPEN_EXISTING, 0, 0);
    if (v == INVALID_HANDLE_VALUE) { puts("  volume serial: skipped (locked)"); return; }
    VOLINFO b{};
    b.Serial.QuadPart = (rng() % 0xFFFFFF) + 0x10000000;
    DWORD sz{};
    if (DeviceIoControl(v, 0x00120008, &b, sizeof b, nullptr, 0, &sz, nullptr))
        puts("  volume serial: done");
    CloseHandle(v);
}

static void mac() {
    ULONG sz{};
    GetAdaptersAddresses(AF_UNSPEC, 0, 0, nullptr, &sz);
    auto* a = (IP_ADAPTER_ADDRESSES*)malloc(sz);
    if (!a || GetAdaptersAddresses(AF_UNSPEC, 0, 0, a, &sz)) return;
    const wchar_t* base = L"SYSTEM\\CurrentControlSet\\Control\\Class\\{4d36e972-e325-11ce-bfc1-08002be10318}";
    for (auto* p = a; p; p = p->Next) {
        for (int i = 0; i < 64; ++i) {
            wchar_t sub[160];
            swprintf_s(sub, L"%s\\%04d", base, i);
            HKEY k;
            if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, sub, 0, KEY_READ | KEY_SET_VALUE, &k)) continue;
            wchar_t id[256]; DWORD n = sizeof id, t{};
            if (!RegQueryValueExW(k, L"NetCfgInstanceId", 0, &t, (BYTE*)id, &n) && !_wcsicmp(id, std::wstring(p->AdapterName, p->AdapterName + lstrlenA(p->AdapterName)).c_str())) {
                std::wstring m = rhex(6);
                m[0] = L'0'; m[1] = L'2';
                RegSetValueExW(k, L"NetworkAddress", 0, REG_SZ, (BYTE*)m.c_str(), (DWORD)((m.size() + 1) * 2));
            }
            RegCloseKey(k);
        }
    }
    free(a);
    puts("  MAC: done");
}

int main() {
    if (!IsUserAnAdmin()) { puts("run as administrator"); return 1; }
    puts("spoofing hardware identifiers");
    reg_set(HKEY_LOCAL_MACHINE, L"SOFTWARE\\Microsoft\\Cryptography", L"MachineGuid", guid());
    puts("  MachineGuid: done");
    reg_set(HKEY_LOCAL_MACHINE, L"SYSTEM\\CurrentControlSet\\Control\\IDConfigDB\\Hardware Profiles\\0001", L"HwProfileGuid", guid());
    puts("  HwProfileGuid: done");
    reg_set(HKEY_LOCAL_MACHINE, L"SYSTEM\\CurrentControlSet\\Control\\ComputerName\\ComputerName", L"ComputerName", L"DESKTOP-" + rhex(4));
    puts("  hostname: done");
    volume_serial();
    mac();
    puts("");
    puts("Reboot, then use a fresh Steam account.");
    puts("SMBIOS UUID and disk serial are untouched - driver level only.");
    return 0;
}