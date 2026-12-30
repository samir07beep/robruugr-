// IL2CPP backend for ROB RUN - replaces the UE4 sdk.hpp
#pragma once
#include "mem.hpp"
#include "ga.hpp"
#include <cmath>
#include <cstdio>
#include <string>
#include <vector>
#include <algorithm>

struct FVector { float X, Y, Z; };
struct FRotator { float Pitch, Yaw, Roll; };
struct FVector2 { float X, Y; };
struct FQuat { float X, Y, Z, W; };
struct alignas(16) FTransform { FQuat Rot; FVector Trans; char pad1[0x4]; FVector Scale; };
template <class T> struct TArray { T* Data; int32_t Num; int32_t Max; };
struct FMinimalViewInfo { FVector Loc; FRotator Rot; float FOV; };

struct Offsets {
    uintptr_t GWorld{}, GObjects{}, GNames{};
    uintptr_t UObject_NamePrivate{}, UObject_ClassPrivate{};
    uintptr_t UWorld_PersistentLevel{}, UWorld_OwningGameInstance{};
    uintptr_t ULevel_Actors{};
    uintptr_t UGameInstance_LocalPlayers{};
    uintptr_t ULocalPlayer_PlayerController{};
    uintptr_t APlayerController_AcknowledgedPawn{}, APlayerController_CameraManager{},
              APlayerController_ControlRotation{}, APlayerController_bIsInVehicle{};
    uintptr_t APlayerCameraManager_Cache{}, APlayerCameraManager_DefaultFOV{};
    uintptr_t AActor_RootComponent{}, AActor_RecentlyRendered{}, AActor_Owner{};
    uintptr_t USceneComponent_Location{}, USceneComponent_Velocity{},
              USceneComponent_ComponentToWorld{};
    uintptr_t APawn_PlayerState{}, APawn_Controller{}, APawn_HeldWeapon{};
    uintptr_t APlayerState_PlayerName{}, APlayerState_Pawn{}, APlayerState_TeamID{};
    uintptr_t ACharacter_Health{}, ACharacter_MaxHealth{}, ACharacter_bIsAiming{}, ACharacter_Mesh{};
    uintptr_t USkinnedMeshComponent_BoneArray{};
    uintptr_t AWeapon_Ammo{}, AWeapon_Recoil{}, AWeapon_Spread{};
    uintptr_t APlayerState_Role{};
    uintptr_t ALoot_Value{};
    uintptr_t ASecurityCamera_Yaw{}, ASecurityCamera_FOV{};
    uintptr_t AHomestead_RaidState{};
    uintptr_t APostProcessVolume_Settings{}, APostProcessVolume_bUnbound{};
    uintptr_t FPostProcess_ExposureMin{}, FPostProcess_ExposureMax{};
    uintptr_t FPostProcess_bOverrideExposureMin{}, FPostProcess_bOverrideExposureMax{};
    uintptr_t AHeightFog_FogDensity{};
    uintptr_t UPrimitiveComponent_bRenderCustomDepth{}, UPrimitiveComponent_CustomDepthValue{};
};
inline Offsets O;

inline FVector add(FVector a, FVector b) { return { a.X + b.X, a.Y + b.Y, a.Z + b.Z }; }
inline FVector sub(FVector a, FVector b) { return { a.X - b.X, a.Y - b.Y, a.Z - b.Z }; }
inline float   dot(FVector a, FVector b) { return a.X * b.X + a.Y * b.Y + a.Z * b.Z; }
inline float   len(FVector v) { return std::sqrt(dot(v, v)); }
inline FVector fwd_from(FRotator r) {
    float p = r.Pitch * 0.017453292f, y = r.Yaw * 0.017453292f;
    return { cosf(p) * cosf(y), cosf(p) * sinf(y), sinf(p) };
}
inline FRotator rot_to(FVector from, FVector to) {
    FVector d = sub(to, from);
    float h = std::sqrt(d.X * d.X + d.Y * d.Y);
    return { atan2f(d.Z, h) * 57.29578f, atan2f(d.Y, d.X) * 57.29578f, 0.f };
}
inline FVector xform(const FTransform& t, FVector v) {
    float x2 = t.Rot.X * 2, y2 = t.Rot.Y * 2, z2 = t.Rot.Z * 2;
    float xx = t.Rot.X * x2, yy = t.Rot.Y * y2, zz = t.Rot.Z * z2;
    float xy = t.Rot.X * y2, xz = t.Rot.X * z2, yz = t.Rot.Y * z2;
    float wx = t.Rot.W * x2, wy = t.Rot.W * y2, wz = t.Rot.W * z2;
    FVector r{ (1 - (yy + zz)) * v.X + (xy - wz) * v.Y + (xz + wy) * v.Z,
               (xy + wz) * v.X + (1 - (xx + zz)) * v.Y + (yz - wx) * v.Z,
               (xz - wy) * v.X + (yz + wx) * v.Y + (1 - (xx + yy)) * v.Z };
    return { r.X + t.Trans.X, r.Y + t.Trans.Y, r.Z + t.Trans.Z };
}

namespace unity {

inline float SCALE = 1.f;
inline constexpr uintptr_t K_NAME = 0x10, K_NS = 0x18, K_PARENT = 0x58,
                           K_FIELDS = 0x80, K_SIZE = 0xF0;
inline constexpr uintptr_t F_TYPE = 0x8, F_OFF = 0x18, F_OFF_ALT = 0x1C, F_NAME_ALT = 0x10;

struct Cls { uintptr_t ptr{}, parent{}, size{}; std::string name, ns; };
struct Fld { std::string name; uintptr_t type{}; int32_t off{}; };
struct V3 { float x, y, z; };

inline HANDLE H;
inline uintptr_t GA, stub, slot, retn, page, entarr, me_mirror;
inline uintptr_t f_domget, f_domasm, f_asmgimg, f_imgcnt, f_imgcls, f_clsname,
                 f_clsparent, f_clsgettype, f_clsmeth, f_attach;
inline uintptr_t dom, ent_class, f_findtype, m_gettransform, m_getposition,
                 m_getforward, m_seteuler, m_camgetmain, m_getfov;
inline int32_t off_transform = -1, off_gameobject = -1, off_model = -1, off_health = -1,
               off_maxhealth = -1, off_name = -1, off_team = -1, off_aiming = -1,
               off_localpos = -1, off_mesh = -1;
inline int field_layout = 0;
inline uintptr_t last_tick{};
inline bool ready{};
inline std::string status = "not started";

inline uintptr_t rd(uintptr_t a) { return mem::read<uintptr_t>(a); }
inline int32_t rdi(uintptr_t a) { return mem::read<int32_t>(a); }
inline float rdf(uintptr_t a) { return mem::read<float>(a); }
inline std::string rstr(uintptr_t p, int max = 96) {
    if (!p) return {};
    char b[128]{};
    SIZE_T n = 0;
    if (!ReadProcessMemory(mem::g_h, (void*)p, b, max, &n) || !n) return {};
    return std::string(b, strnlen(b, (size_t)n));
}

inline std::string rep_path() {
    char p[MAX_PATH]{};
    GetModuleFileNameA(nullptr, p, MAX_PATH);
    std::string s(p);
    size_t k = s.find_last_of("\\/");
    if (k != std::string::npos) s.resize(k + 1); else s.clear();
    return s + "unity_report.txt";
}
inline void report(const char* k, long long v) {
    FILE* f = fopen(rep_path().c_str(), "a");
    if (f) { fprintf(f, "%-22s 0x%llX\n", k, v); fclose(f); }
}
inline void report_s(const char* k, const std::string& v) {
    FILE* f = fopen(rep_path().c_str(), "a");
    if (f) { fprintf(f, "%-22s %s\n", k, v.c_str()); fclose(f); }
}
inline void fail(const std::string& why) {
    report_s("FAIL", why);
    status = why;
}

inline uintptr_t export_of(uintptr_t base, const char* want) {
    IMAGE_DOS_HEADER dos{};
    if (!ReadProcessMemory(mem::g_h, (void*)base, &dos, sizeof(dos), nullptr)) return 0;
    IMAGE_NT_HEADERS64 nt{};
    if (!ReadProcessMemory(mem::g_h, (void*)(base + dos.e_lfanew), &nt, sizeof(nt), nullptr)) return 0;
    auto& ed = nt.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
    if (!ed.VirtualAddress) return 0;
    IMAGE_EXPORT_DIRECTORY dir{};
    if (!ReadProcessMemory(mem::g_h, (void*)(base + ed.VirtualAddress), &dir, sizeof(dir), nullptr)) return 0;
    std::vector<uint32_t> names(dir.NumberOfNames), fns(dir.NumberOfFunctions);
    std::vector<uint16_t> ords(dir.NumberOfNames);
    if (!names.size() || !fns.size()) return 0;
    if (!ReadProcessMemory(mem::g_h, (void*)(base + dir.AddressOfNames), names.data(), names.size() * 4, nullptr)) return 0;
    if (!ReadProcessMemory(mem::g_h, (void*)(base + dir.AddressOfNameOrdinals), ords.data(), ords.size() * 2, nullptr)) return 0;
    if (!ReadProcessMemory(mem::g_h, (void*)(base + dir.AddressOfFunctions), fns.data(), fns.size() * 4, nullptr)) return 0;
    for (DWORD i = 0; i < dir.NumberOfNames; ++i) {
        if (rstr(base + names[i], 64) != want) continue;
        uint16_t o = ords[i];
        return o < fns.size() ? base + fns[o] : 0;
    }
    return 0;
}

inline void call(uintptr_t fn, uintptr_t a1 = 0, uintptr_t a2 = 0) {
    uint8_t c[80]; size_t i = 0;
    auto imm = [&](uint8_t reg, uint64_t v) { c[i++] = 0x48; c[i++] = (uint8_t)(0xB8 + reg); memcpy(c + i, &v, 8); i += 8; };
    imm(0, f_attach ? f_attach : retn); imm(1, dom); c[i++] = 0xFF; c[i++] = 0xD0;
    imm(0, fn); imm(1, a1); imm(2, a2); c[i++] = 0xFF; c[i++] = 0xD0;
    imm(3, slot); c[i++] = 0x48; c[i++] = 0x89; c[i++] = 0x03;
    c[i++] = 0xF2; c[i++] = 0x0F; c[i++] = 0x11; c[i++] = 0x43; c[i++] = 0x08;
    c[i++] = 0xF2; c[i++] = 0x0F; c[i++] = 0x11; c[i++] = 0x4B; c[i++] = 0x10;
    c[i++] = 0xC3;
    WriteProcessMemory(mem::g_h, (void*)stub, c, i, nullptr);
    uint64_t z[3]{}; WriteProcessMemory(mem::g_h, (void*)slot, z, sizeof(z), nullptr);
    HANDLE t = CreateRemoteThread(mem::g_h, nullptr, 0, (LPTHREAD_START_ROUTINE)stub, nullptr, 0, nullptr);
    if (t) { WaitForSingleObject(t, 20000); CloseHandle(t); }
    else report("last_createremotethread_err", GetLastError());
}
inline uintptr_t callp(uintptr_t fn, uintptr_t a1 = 0, uintptr_t a2 = 0) {
    call(fn, a1, a2); uint64_t r = 0;
    ReadProcessMemory(mem::g_h, (void*)slot, &r, 8, nullptr); return (uintptr_t)r;
}
inline V3 call_v3(uintptr_t fn, uintptr_t self) {
    uint8_t c[96]; size_t i = 0;
    auto imm = [&](uint8_t reg, uint64_t v) { c[i++] = 0x48; c[i++] = (uint8_t)(0xB8 + reg); memcpy(c + i, &v, 8); i += 8; };
    imm(0, f_attach ? f_attach : retn); imm(1, dom); c[i++] = 0xFF; c[i++] = 0xD0;
    imm(0, fn); imm(1, self); c[i++] = 0xFF; c[i++] = 0xD0;
    imm(3, slot); c[i++] = 0x48; c[i++] = 0x89; c[i++] = 0x03;
    c[i++] = 0xF2; c[i++] = 0x0F; c[i++] = 0x11; c[i++] = 0x43; c[i++] = 0x08;
    c[i++] = 0xF2; c[i++] = 0x0F; c[i++] = 0x11; c[i++] = 0x4B; c[i++] = 0x10;
    c[i++] = 0xC3;
    WriteProcessMemory(mem::g_h, (void*)stub, c, i, nullptr);
    uint64_t z[3]{}; WriteProcessMemory(mem::g_h, (void*)slot, z, sizeof(z), nullptr);
    HANDLE t = CreateRemoteThread(mem::g_h, nullptr, 0, (LPTHREAD_START_ROUTINE)stub, nullptr, 0, nullptr);
    if (t) { WaitForSingleObject(t, 20000); CloseHandle(t); }
    uint64_t raw[3]{};
    ReadProcessMemory(mem::g_h, (void*)slot, raw, sizeof(raw), nullptr);
    V3 v{}; memcpy(&v.x, &raw[1], 4); memcpy(&v.y, (char*)&raw[1] + 4, 4); memcpy(&v.z, &raw[2], 4);
    return v;
}
inline void set_v3(uintptr_t fn, uintptr_t self, V3 v) {
    uint8_t c[96]; size_t i = 0;
    auto imm = [&](uint8_t reg, uint64_t x) { c[i++] = 0x48; c[i++] = (uint8_t)(0xB8 + reg); memcpy(c + i, &x, 8); i += 8; };
    uint64_t xy = 0, z = 0;
    memcpy(&xy, &v.x, 4); memcpy((char*)&xy + 4, &v.y, 4); memcpy(&z, &v.z, 4);
    imm(0, f_attach ? f_attach : retn); imm(1, dom); c[i++] = 0xFF; c[i++] = 0xD0;
    imm(0, fn); imm(1, self);
    c[i++] = 0x48; c[i++] = 0xB8; memcpy(c + i, &xy, 8); i += 8;
    c[i++] = 0x66; c[i++] = 0x48; c[i++] = 0x0F; c[i++] = 0x6E; c[i++] = 0xC0;
    c[i++] = 0x48; c[i++] = 0xB8; memcpy(c + i, &z, 8); i += 8;
    c[i++] = 0x66; c[i++] = 0x48; c[i++] = 0x0F; c[i++] = 0x6E; c[i++] = 0xC8;
    c[i++] = 0xFF; c[i++] = 0xD0; c[i++] = 0xC3;
    WriteProcessMemory(mem::g_h, (void*)stub, c, i, nullptr);
    HANDLE t = CreateRemoteThread(mem::g_h, nullptr, 0, (LPTHREAD_START_ROUTINE)stub, nullptr, 0, nullptr);
    if (t) { WaitForSingleObject(t, 20000); CloseHandle(t); }
}

inline int32_t field_off(uintptr_t f) {
    if (!f) return -1;
    return field_layout == 2 ? rdi(f + F_OFF_ALT) : rdi(f + F_OFF);
}
inline std::string fld_name(uintptr_t f) {
    if (!f) return {};
    return rstr(rd(field_layout == 2 ? f + F_NAME_ALT : f));
}
inline uintptr_t fld_type(uintptr_t f) {
    uintptr_t t = f ? rd(f + F_TYPE) : 0;
    return t ? rd(t) : 0;
}
inline std::string cls_name(uintptr_t k) { return k ? rstr(rd(k + K_NAME)) : std::string{}; }
inline bool derives(uintptr_t k, const char* want, int depth = 6) {
    for (int d = 0; d < depth && k; ++d) {
        if (cls_name(k) == want) return true;
        k = rd(k + K_PARENT);
    }
    return false;
}
inline std::vector<Fld> fields_of(uintptr_t k) {
    std::vector<Fld> out;
    uintptr_t f = rd(k + K_FIELDS);
    for (int i = 0; i < 400 && f; ++i) {
        uintptr_t t = fld_type(f);
        if (!t && !rd(f)) break;
        Fld x; x.name = fld_name(f); x.type = t; x.off = field_off(f);
        if (!x.name.empty()) out.push_back(x);
        f += 0x20;
    }
    return out;
}
inline uintptr_t meth(uintptr_t klass, const char* name, int argc) {
    if (!klass || !f_clsmeth) return 0;
    (void)argc;
    uintptr_t m = callp(f_clsmeth, klass, (uintptr_t)name);
    return m ? rd(m) : 0;
}

inline std::vector<Cls>& classes() {
    static std::vector<Cls> v;
    if (!v.empty()) return v;
    uintptr_t cnt_slot = page + 0x78000;
    call(f_domasm, dom, cnt_slot);
    size_t n = 0; uintptr_t asms = 0;
    ReadProcessMemory(mem::g_h, (void*)cnt_slot, &n, 8, nullptr);
    ReadProcessMemory(mem::g_h, (void*)(cnt_slot + 8), &asms, 8, nullptr);
    report("assembly_count", (long long)n);
    if (n > 512) n = 512;
    for (size_t a = 0; a < n; ++a) {
        uintptr_t asm_ = rd(asms + a * 8);
        if (!asm_) continue;
        uintptr_t img = callp(f_asmgimg, asm_);
        if (!img) continue;
        int cc = (int)callp(f_imgcnt, img);
        if (cc > 20000) cc = 20000;
        for (int i = 0; i < cc; ++i) {
            uintptr_t k = callp(f_imgcls, img, (uintptr_t)i);
            if (!k) continue;
            Cls c; c.ptr = k;
            c.name = cls_name(k);
            if (c.name.empty()) continue;
            c.ns = rstr(rd(k + K_NS));
            c.parent = rd(k + K_PARENT);
            c.size = rdi(k + K_SIZE);
            v.push_back(std::move(c));
        }
    }
    return v;
}

inline bool detect_layout() {
    auto& cs = classes();
    for (auto& c : cs) {
        if (c.name != "Object" && c.name != "Component") continue;
        uintptr_t f = rd(c.ptr + K_FIELDS);
        if (!f) continue;
        if (rd(f + 0x10) == c.ptr) { field_layout = 1; return true; }
        if (rd(f) == c.ptr) { field_layout = 2; return true; }
    }
    return false;
}

inline int score(const Cls& c) {
    if (!derives(c.parent, "MonoBehaviour")) return -1;
    int s = 6;
    if (derives(c.parent, "Component", 3)) s += 2;
    if (derives(c.parent, "Object", 5)) s += 2;
    if (c.size < 0x180 || c.size > 0x800) s -= 6;
    auto f = fields_of(c.ptr);
    if (f.size() < 12) s -= 6;
    if (f.size() > 160) s -= 3;
    for (auto& x : f) {
        if (!x.type) continue;
        std::string t = cls_name(x.type);
        if (t == "Transform") s += 3;
        if (t == "GameObject") s += 2;
        if (t == "Animator") s += 4;
        if (t == "SkinnedMeshRenderer" || derives(x.type, "SkinnedMeshRenderer", 3)) s += 4;
        if (t == "Renderer" || derives(x.type, "Renderer", 3)) s += 2;
    }
    return s;
}

inline bool resolve() {
    if (ready) return true;
    report_s("---", "resolve start");
    if (!mem::ensure_write()) { fail("no write access - run as admin"); return false; }
    H = mem::g_h;
    report("pid", (long long)mem::g_pid);
    if (!H) { fail("no process handle"); return false; }

    report_s("exe", proc_exe(H));
    report_s("step", "locating gameassembly");
    GA = find_ga();
    if (GA) report_s("ga_via", "peb/scan");
    HMODULE mods[2048]; DWORD need = 0;
    if (!EnumProcessModules(H, mods, sizeof(mods), &need)) { report_s("warn", "EnumProcessModules failed"); need = 0; }
    for (DWORD i = 0; i < need / sizeof(HMODULE); ++i) {
        wchar_t p[MAX_PATH]{};
        if (!GetModuleFileNameExW(H, mods[i], p, MAX_PATH)) continue;
        if (wcsstr(p, L"GameAssembly.dll")) { GA = (uintptr_t)mods[i]; break; }
    }
    if (!GA) {
        HANDLE s = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE | TH32CS_SNAPMODULE32, mem::g_pid);
        if (s != INVALID_HANDLE_VALUE) {
            MODULEENTRY32W me{ sizeof(me) };
            for (BOOL ok = Module32FirstW(s, &me); ok; ok = Module32NextW(s, &me))
                if (wcsstr(me.szModule, L"GameAssembly")) { GA = (uintptr_t)me.modBaseAddr; break; }
            CloseHandle(s);
        }
    }
    if (!GA) { fail("GameAssembly.dll not found in process"); return false; }
    report("gameassembly", (long long)GA);

    stub = (uintptr_t)VirtualAllocEx(H, nullptr, 0x1000, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    slot = (uintptr_t)VirtualAllocEx(H, nullptr, 0x1000, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    page = (uintptr_t)VirtualAllocEx(H, nullptr, 0x80000, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    report("stub", (long long)stub); report("slot", (long long)slot); report("page", (long long)page);
    if (!stub || !slot || !page) { fail("VirtualAllocEx failed err " + std::to_string(GetLastError())); return false; }
    uint8_t r = 0xC3; WriteProcessMemory(H, (void*)stub, &r, 1, nullptr); retn = stub;
    entarr = page + 0x1000;

    f_domget = export_of(GA, "il2cpp_domain_get");
    f_domasm = export_of(GA, "il2cpp_domain_get_assemblies");
    f_asmgimg = export_of(GA, "il2cpp_assembly_get_image");
    f_imgcnt = export_of(GA, "il2cpp_image_get_class_count");
    f_imgcls = export_of(GA, "il2cpp_image_get_class");
    f_clsname = export_of(GA, "il2cpp_class_get_name");
    f_clsparent = export_of(GA, "il2cpp_class_get_parent");
    f_clsgettype = export_of(GA, "il2cpp_class_get_type");
    f_clsmeth = export_of(GA, "il2cpp_class_get_method_from_name");
    f_attach = export_of(GA, "il2cpp_thread_attach");
    report("exp_domget", (long long)f_domget); report("exp_findtype", (long long)f_clsmeth);
    if (!f_domget || !f_domasm || !f_asmgimg || !f_imgcnt || !f_imgcls || !f_clsmeth) {
        fail("il2cpp exports missing"); return false;
    }

    dom = 0;
    for (int i = 0; i < 60 && !dom; ++i) { dom = callp(f_domget); if (!dom) Sleep(250); }
    report("domain", (long long)dom);
    if (!dom) { fail("no il2cpp domain - remote calls blocked or game still loading"); return false; }
    call(f_attach ? f_attach : retn, dom);

    if (!detect_layout()) { fail("FieldInfo layout unknown"); return false; }

    auto& cs = classes();
    report("classes", (long long)cs.size());
    if (cs.empty()) { fail("class enumeration returned 0"); return false; }

    Cls* best = nullptr; int bs = 0;
    for (auto& c : cs) { int s = score(c); if (s > bs) { bs = s; best = &c; } }
    if (!best) { fail("no MonoBehaviour classes"); return false; }
    report("best_score", bs);
    report_s("best_class", best->ns + "." + best->name);
    if (bs < 10) { fail("entity score too low"); return false; }
    ent_class = best->ptr;
    report("entity_size", (long long)best->size);

    uintptr_t obj_k = 0, transform_k = 0, comp_k = 0, camera_k = 0;
    for (auto& c : cs) {
        if (c.ns != "UnityEngine") continue;
        if (c.name == "Object") obj_k = c.ptr;
        else if (c.name == "Transform") transform_k = c.ptr;
        else if (c.name == "Component") comp_k = c.ptr;
        else if (c.name == "Camera") camera_k = c.ptr;
    }
    if (!obj_k || !transform_k || !camera_k || !comp_k) { fail("Unity core types missing"); return false; }

    f_findtype = meth(obj_k, "FindObjectsOfType", 1);
    m_gettransform = meth(comp_k, "get_transform", 0);
    m_getposition = meth(transform_k, "get_position", 0);
    m_getforward = meth(transform_k, "get_forward", 0);
    m_seteuler = meth(transform_k, "set_eulerAngles", 1);
    m_camgetmain = meth(camera_k, "get_main", 0);
    m_getfov = meth(camera_k, "get_fieldOfView", 0);
    report("m_findtype", (long long)f_findtype); report("m_getpos", (long long)m_getposition);
    report("m_main", (long long)m_camgetmain);
    if (!f_findtype || !m_gettransform || !m_getposition || !m_camgetmain) {
        fail("core method pointers missing"); return false;
    }

    for (auto& x : fields_of(transform_k))
        if (x.name == "m_LocalPosition") { off_localpos = x.off; break; }

    std::vector<Fld> models;
    for (auto& x : fields_of(ent_class)) {
        if (!x.type) continue;
        std::string t = cls_name(x.type);
        if (t == "Transform" && off_transform < 0) off_transform = x.off;
        else if (t == "GameObject" && off_gameobject < 0) off_gameobject = x.off;
        else if ((t == "Animator" || derives(x.type, "Renderer", 4)) && off_mesh < 0) off_mesh = x.off;
        else if (derives(x.type, "MonoBehaviour", 4)) {
            bool has_str = false, has_int = false;
            for (auto& s : fields_of(x.type)) {
                std::string st = cls_name(s.type);
                if (st == "String") has_str = true;
                if (st == "Int32") has_int = true;
            }
            if (has_str || has_int) models.push_back(x);
        }
    }
    for (auto& mf : models) {
        auto sub = fields_of(mf.type);
        for (auto& s : sub) {
            std::string st = cls_name(s.type);
            if (st == "String" && off_name < 0) off_name = s.off;
            if (st == "Int32" && off_team < 0) off_team = s.off;
            if (st == "Boolean" && off_aiming < 0) off_aiming = s.off;
        }
        for (size_t i = 0; i + 1 < sub.size(); ++i) {
            if (cls_name(sub[i].type) != "Single" || cls_name(sub[i + 1].type) != "Single") continue;
            if (sub[i + 1].off - sub[i].off != 4) continue;
            off_health = sub[i].off; off_maxhealth = sub[i + 1].off; off_model = mf.off;
            break;
        }
        if (off_health >= 0) break;
    }
    if (off_model < 0 && !models.empty()) off_model = models.front().off;

    O.GWorld = page;
    O.UWorld_PersistentLevel = 0;
    O.ULevel_Actors = 0x10;
    O.APawn_PlayerState = (uintptr_t)off_model;
    O.ACharacter_Health = (uintptr_t)off_health;
    O.ACharacter_MaxHealth = (uintptr_t)off_maxhealth;
    O.ACharacter_bIsAiming = (uintptr_t)off_aiming;
    O.ACharacter_Mesh = (uintptr_t)off_mesh;
    O.AActor_RootComponent = (uintptr_t)off_transform;
    O.APlayerState_PlayerName = (uintptr_t)off_name;
    O.APlayerState_Role = (uintptr_t)off_team;
    O.APlayerState_TeamID = (uintptr_t)off_team;
    O.APlayerController_ControlRotation = 0x40;
    O.USceneComponent_Location = (uintptr_t)off_localpos;
    O.UObject_NamePrivate = 0x10;
    O.UObject_ClassPrivate = 0;

    uintptr_t self = page; WriteProcessMemory(H, (void*)page, &self, 8, nullptr);

    report("off_transform", off_transform);
    report("off_localpos", off_localpos);
    report("off_model", off_model);
    report("off_health", off_health);
    report("off_maxhealth", off_maxhealth);
    report("off_name", off_name);
    report("off_team", off_team);
    report_s("status", "resolved");
    status = "resolved";
    ready = true;
    return true;
}

inline FVector ue(V3 v) { return { v.z, v.x, v.y }; }

inline uintptr_t transform_of(uintptr_t o) {
    if (!o) return 0;
    uintptr_t t = off_transform >= 0 ? rd(o + off_transform) : 0;
    return t ? t : callp(m_gettransform, o);
}
inline FVector world_pos(uintptr_t o) {
    uintptr_t t = transform_of(o);
    return t ? ue(call_v3(m_getposition, t)) : FVector{};
}
inline uintptr_t camera_obj() { return callp(m_camgetmain); }

inline void refresh(uintptr_t cam) {
    if (!ready) return;
    uint64_t now = GetTickCount64();
    if (now - last_tick < 33) return;
    last_tick = now;

    uintptr_t arr = callp(f_findtype, callp(f_clsgettype, ent_class));
    int n = arr ? rdi(arr + 0x18) : 0;
    if (n < 0) n = 0; if (n > 200) n = 200;
    std::vector<uintptr_t> list; list.reserve(n);
    uint8_t buf[0x800];
    int c = 0;
    for (int i = 0; i < n; ++i) {
        uintptr_t o = rd(arr + 0x20 + i * 8);
        if (!o) continue;
        uintptr_t m = entarr + (uintptr_t)c * 0x800;
        if (!ReadProcessMemory(H, (void*)o, buf, sizeof(buf), nullptr)) continue;
        WriteProcessMemory(H, (void*)m, buf, sizeof(buf), nullptr);
        list.push_back(m); ++c;
        if (c >= 200) break;
    }
    uintptr_t data = entarr; int cnt = c, mx = c;
    WriteProcessMemory(H, (void*)(page + 0x10), &data, 8, nullptr);
    WriteProcessMemory(H, (void*)(page + 0x18), &cnt, 4, nullptr);
    WriteProcessMemory(H, (void*)(page + 0x1C), &mx, 4, nullptr);

    me_mirror = 0;
    uintptr_t ct0 = transform_of(cam ? cam : camera_obj());
    FVector cp = ct0 ? ue(call_v3(m_getposition, ct0)) : FVector{};
    float bd = 1e30f;
    for (size_t i = 0; i < list.size() && i < 64; ++i) {
        float d = len(sub(world_pos(list[i]), cp));
        if (d < bd) { bd = d; me_mirror = list[i]; }
    }

    FRotator want = mem::read<FRotator>(page + 0x840);
    static FRotator applied{};
    if (fabsf(want.Pitch - applied.Pitch) > 0.05f || fabsf(want.Yaw - applied.Yaw) > 0.05f) {
        uintptr_t ct = transform_of(cam ? cam : camera_obj());
        if (ct && m_seteuler) { set_v3(m_seteuler, ct, { -want.Pitch, want.Yaw, 0.f }); applied = want; }
    }
}

} // namespace unity

inline uintptr_t world() {
    if (!unity::resolve()) return 0;
    unity::refresh(unity::camera_obj());
    return unity::page;
}
inline uintptr_t local_pc() { return unity::page + 0x800; }
inline uintptr_t local_pawn() { unity::refresh(unity::camera_obj()); return unity::me_mirror; }

inline bool read_camera(FMinimalViewInfo& out) {
    if (!unity::resolve()) return false;
    uintptr_t cam = unity::camera_obj();
    if (!cam) return false;
    uintptr_t t = unity::transform_of(cam);
    if (!t) return false;
    float fov = 0.f;
    unity::call(unity::m_getfov, cam);
    ReadProcessMemory(unity::H, (void*)(unity::slot + 8), &fov, 4, nullptr);
    if (!(fov > 1.f && fov < 179.f)) return false;
    FVector pos = unity::ue(unity::call_v3(unity::m_getposition, t));
    FVector fwd = unity::ue(unity::call_v3(unity::m_getforward, t));
    out.Loc = pos;
    out.Rot = { asinf(fwd.Z) * 57.29578f, atan2f(fwd.Y, fwd.X) * 57.29578f, 0.f };
    out.FOV = fov;
    return true;
}

inline bool w2s(FVector w, const FMinimalViewInfo& c, float sw, float sh, FVector2& out) {
    FVector d = sub(w, c.Loc);
    float p = c.Rot.Pitch * 0.017453292f, y = c.Rot.Yaw * 0.017453292f, r = c.Rot.Roll * 0.017453292f;
    float SP = sinf(p), CP = cosf(p), SY = sinf(y), CY = cosf(y), SR = sinf(r), CR = cosf(r);
    FVector X{ CP * CY, CP * SY, SP };
    FVector Y{ SR * SP * CY - CR * SY, SR * SP * SY + CR * CY, -SR * CP };
    FVector Z{ -(CR * SP * CY + SR * SY), CY * SR - CR * SP * SY, CR * CP };
    float cx = dot(d, X), cy = dot(d, Y), cz = dot(d, Z);
    if (cx < 1.f) return false;
    float t = tanf(c.FOV * 0.017453292f * 0.5f);
    out.X = sw * 0.5f * (1.f + cy / (cx * t));
    out.Y = sh * 0.5f * (1.f - cz / (cx * t));
    return out.X > -sw && out.X < sw * 2 && out.Y > -sh && out.Y < sh * 2;
}

inline std::string fname(uintptr_t, int32_t) { return {}; }

inline std::string obj_class(uintptr_t o) {
    uintptr_t k = o ? mem::read<uintptr_t>(o) : 0;
    if (!k) return {};
    static const char* keys[] = { "Loot","Bag","Container","CashCharger","LootSpot","Cargo",
        "Vehicle","Car","Truck","Bike","SecurityCamera","CCTV","Homestead","Plot","Grenade",
        "PostProcessVolume","HeightFog" };
    for (uintptr_t c = k, d = 0; c && d < 6; c = mem::read<uintptr_t>(c + unity::K_PARENT), ++d) {
        std::string n = unity::cls_name(c);
        for (auto key : keys) if (n.find(key) != std::string::npos) return key;
    }
    return unity::cls_name(k);
}
inline std::string obj_name(uintptr_t o) { return obj_class(o); }

inline std::string ue_string(uintptr_t a) {
    if (!a) return {};
    int32_t n = mem::read<int32_t>(a + 0x10);
    if (n <= 0 || n > 512) return {};
    std::wstring w((size_t)n, L'\0');
    if (!ReadProcessMemory(mem::g_h, (void*)(a + 0x14), w.data(), (size_t)n * 2, nullptr)) return {};
    int c = WideCharToMultiByte(CP_UTF8, 0, w.data(), n, nullptr, 0, nullptr, nullptr);
    std::string out((size_t)c, 0);
    WideCharToMultiByte(CP_UTF8, 0, w.data(), n, out.data(), c, nullptr, nullptr);
    return out;
}
