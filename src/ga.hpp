// GameAssembly.dll base discovery for EAC-protected processes
#pragma once
#include <windows.h>
#include <winternl.h>
#include <tlhelp32.h>
#include <vector>
#include <string>
#include <cstring>

namespace unity {

inline std::string proc_exe(HANDLE h) {
    wchar_t p[MAX_PATH]{}; DWORD n = MAX_PATH;
    if (!QueryFullProcessImageNameW(h, 0, p, &n)) return "?";
    std::wstring w(p, n);
    int c = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    std::string s((size_t)c, 0);
    WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), s.data(), c, nullptr, nullptr);
    return s;
}

// PEB -> Ldr -> InLoadOrderModuleList, only needs VM_READ
inline uintptr_t ga_from_peb(HANDLE h) {
    using PFN = LONG(NTAPI*)(HANDLE, ULONG, PVOID, ULONG, PULONG);
    auto fn = (PFN)GetProcAddress(GetModuleHandleA("ntdll.dll"), "NtQueryInformationProcess");
    if (!fn) return 0;
    struct PBI { PVOID r1; PVOID peb; PVOID r2[2]; ULONG_PTR r3; } pbi{};
    if (fn(h, 0, &pbi, sizeof(pbi), nullptr) < 0 || !pbi.peb) return 0;
    uintptr_t ldr = mem::read<uintptr_t>((uintptr_t)pbi.peb + 0x18);
    if (!ldr) return 0;
    uintptr_t head = ldr + 0x10;
    uintptr_t e = mem::read<uintptr_t>(head);
    for (int i = 0; i < 500 && e && e != head; ++i) {
        uintptr_t base = mem::read<uintptr_t>(e + 0x30);
        uint16_t len = mem::read<uint16_t>(e + 0x58);
        uintptr_t buf = mem::read<uintptr_t>(e + 0x60);
        if (base && len && len < 520 && buf) {
            wchar_t name[261]{};
            if (ReadProcessMemory(h, (void*)buf, name, len, nullptr)) {
                name[len / 2] = 0;
                if (wcsstr(name, L"GameAssembly")) return base;
            }
        }
        e = mem::read<uintptr_t>(e);
    }
    return 0;
}

// last resort: find a PE image whose export table exports il2cpp_domain_get
inline uintptr_t ga_from_scan(HANDLE h) {
    SYSTEM_INFO si{}; GetSystemInfo(&si);
    uintptr_t p = (uintptr_t)si.lpMinimumApplicationAddress;
    uintptr_t end = (uintptr_t)si.lpMaximumApplicationAddress;
    int regions = 0;
    while (p < end && regions < 80000) {
        MEMORY_BASIC_INFORMATION mbi{};
        if (!VirtualQueryEx(h, (void*)p, &mbi, sizeof(mbi))) break;
        ++regions;
        uintptr_t b = (uintptr_t)mbi.BaseAddress;
        uintptr_t step = mbi.RegionSize ? mbi.RegionSize : 0x1000;
        if (mbi.State == MEM_COMMIT && mbi.Protect && !(mbi.Protect & PAGE_GUARD) &&
            !(mbi.Protect & PAGE_NOACCESS)) {
            char mz[2]{};
            if (ReadProcessMemory(h, (void*)b, mz, 2, nullptr) && mz[0] == 'M' && mz[1] == 'Z') {
                IMAGE_DOS_HEADER dos{};
                if (ReadProcessMemory(h, (void*)b, &dos, sizeof(dos), nullptr) &&
                    dos.e_lfanew > 0 && dos.e_lfanew < 0x1000) {
                    IMAGE_NT_HEADERS64 nt{};
                    if (ReadProcessMemory(h, (void*)(b + dos.e_lfanew), &nt, sizeof(nt), nullptr) &&
                        nt.Signature == IMAGE_NT_SIGNATURE) {
                        auto& ed = nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
                        if (ed.VirtualAddress && ed.Size > 0) {
                            IMAGE_EXPORT_DIRECTORY dir{};
                            if (ReadProcessMemory(h, (void*)(b + ed.VirtualAddress), &dir, sizeof(dir), nullptr) &&
                                dir.NumberOfNames > 0 && dir.NumberOfNames < 8000) {
                                std::vector<uint32_t> na(dir.NumberOfNames);
                                if (ReadProcessMemory(h, (void*)(b + dir.AddressOfNames), na.data(), na.size() * 4, nullptr)) {
                                    for (DWORD i = 0; i < dir.NumberOfNames; ++i) {
                                        char nm[64]{};
                                        if (ReadProcessMemory(h, (void*)(b + na[i]), nm, 63, nullptr) &&
                                            strstr(nm, "il2cpp_domain_get")) return b;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        p = b + step;
    }
    return 0;
}

inline uintptr_t find_ga() {
    uintptr_t r = ga_from_peb(mem::g_h);
    if (r) return r;
    return ga_from_scan(mem::g_h);
}

}
