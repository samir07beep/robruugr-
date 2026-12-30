@echo off
setlocal
set "ROOT=%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:ROOT+'make_project.bat'); iex $s.Substring($s.LastIndexOf('#PSSTART'))"
if errorlevel 1 (
    echo.
    echo Generation failed - scroll up.
    pause
    exit /b 1
)
exit /b
#PSSTART
$ErrorActionPreference = 'Stop'
$root = $env:ROOT
$files = [ordered]@{}

# ---------------------------------------------------------------- CMake
$files['CMakeLists.txt'] = @'
cmake_minimum_required(VERSION 3.20)
project(robrun CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release)
endif()

add_compile_options(/utf-8 /W3 /wd4267 /wd4244)
add_compile_definitions(_CRT_SECURE_NO_WARNINGS NOMINMAX WIN32_LEAN_AND_MEAN)

include(FetchContent)
FetchContent_Declare(imgui
    GIT_REPOSITORY https://github.com/ocornut/imgui
    GIT_TAG docking
    GIT_SHALLOW TRUE)
FetchContent_Declare(json
    GIT_REPOSITORY https://github.com/nlohmann/json
    GIT_TAG v3.11.3
    GIT_SHALLOW TRUE)
FetchContent_MakeAvailable(imgui json)

add_library(imgui_lib STATIC
    ${imgui_SOURCE_DIR}/imgui.cpp
    ${imgui_SOURCE_DIR}/imgui_draw.cpp
    ${imgui_SOURCE_DIR}/imgui_tables.cpp
    ${imgui_SOURCE_DIR}/imgui_widgets.cpp
    ${imgui_SOURCE_DIR}/backends/imgui_impl_dx11.cpp
    ${imgui_SOURCE_DIR}/backends/imgui_impl_win32.cpp)
target_include_directories(imgui_lib PUBLIC ${imgui_SOURCE_DIR} ${imgui_SOURCE_DIR}/backends)
# Obsolete ImGui overloads enabled for cross-version compatibility

add_executable(robrun
    src/main.cpp src/cheat.cpp src/esp2.cpp src/aim2.cpp src/misc2.cpp)
target_include_directories(robrun PRIVATE src)
target_link_libraries(robrun PRIVATE imgui_lib nlohmann_json::nlohmann_json d3d11 dxgi dwmapi shell32)
target_link_options(robrun PRIVATE /SUBSYSTEM:WINDOWS /ENTRY:wWinMainCRTStartup)

add_executable(dump dump/dump.cpp)
target_include_directories(dump PRIVATE src)

add_executable(spoof spoof/spoof.cpp)
target_link_libraries(spoof PRIVATE iphlpapi shell32)
'@

# ---------------------------------------------------------------- mem
$files['src/mem.hpp'] = @'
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
    if (g_writable) return true;
    HANDLE h = OpenProcess(PROCESS_VM_READ | PROCESS_VM_WRITE |
                           PROCESS_QUERY_INFORMATION, FALSE, g_pid);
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
    if (bytes.empty()) return 0;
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
'@

# ---------------------------------------------------------------- sdk
$files['src/sdk.hpp'] = @'
#pragma once
#include "mem.hpp"
#include <cmath>
#include <string>

struct FVector { float X, Y, Z; };
struct FRotator { float Pitch, Yaw, Roll; };
struct FVector2 { float X, Y; };
struct FQuat { float X, Y, Z, W; };
struct FTransform { FQuat Rot; char pad0[0xC]; FVector Trans; char pad1[0x4]; FVector Scale; };
template <class T> struct TArray { T* Data; int32_t Num; int32_t Max; };

struct FMinimalViewInfo {
    FVector  Loc;
    char     pad0[0xC];
    FRotator Rot;
    char     pad1[0xC];
    float    FOV;
};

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
    uintptr_t ACharacter_Health{}, ACharacter_MaxHealth{}, ACharacter_bIsAiming{};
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

inline FVector xform(const FTransform& t, FVector v) {
    float x2 = t.Rot.X * 2, y2 = t.Rot.Y * 2, z2 = t.Rot.Z * 2;
    float xx = t.Rot.X * x2, yy = t.Rot.Y * y2, zz = t.Rot.Z * z2;
    float xy = t.Rot.X * y2, xz = t.Rot.X * z2, yz = t.Rot.Y * z2;
    float wx = t.Rot.W * x2, wy = t.Rot.W * y2, wz = t.Rot.W * z2;
    FVector r{
        (1 - (yy + zz)) * v.X + (xy - wz) * v.Y + (xz + wy) * v.Z,
        (xy + wz) * v.X + (1 - (xx + zz)) * v.Y + (yz - wx) * v.Z,
        (xz - wy) * v.X + (yz + wx) * v.Y + (1 - (xx + yy)) * v.Z };
    return { r.X + t.Trans.X, r.Y + t.Trans.Y, r.Z + t.Trans.Z };
}

inline FVector fwd_from(FRotator r) {
    float p = r.Pitch * 0.017453292f, y = r.Yaw * 0.017453292f;
    return { cosf(p) * cosf(y), cosf(p) * sinf(y), sinf(p) };
}

inline FRotator rot_to(FVector from, FVector to) {
    FVector d = sub(to, from);
    float h = std::sqrt(d.X * d.X + d.Y * d.Y);
    return { atan2f(d.Z, h) * 57.29578f, atan2f(d.Y, d.X) * 57.29578f, 0.f };
}

inline std::string fname(uintptr_t pool, int32_t idx) {
    if (!idx || !pool) return {};
    uintptr_t chunk = mem::read<uintptr_t>(pool + 8 + 8 * (idx >> 16));
    if (!chunk) return {};
    uintptr_t entry = chunk + (uint16_t)idx * 2;
    uint16_t hdr = mem::read<uint16_t>(entry);
    if (!hdr) return {};
    int n = (hdr >> 6) & 0x3FF;
    std::string out(n, 0);
    if (hdr & 1) {
        std::wstring w(n, 0);
        ReadProcessMemory(mem::g_h, (void*)(entry + 2), w.data(), n * 2, nullptr);
        for (int i = 0; i < n; ++i) out[i] = (char)w[i];
    } else ReadProcessMemory(mem::g_h, (void*)(entry + 2), out.data(), n, nullptr);
    return out;
}

inline std::string obj_name(uintptr_t obj) {
    if (!obj) return {};
    return fname(mem::read<uintptr_t>(O.GNames), mem::read<int32_t>(obj + O.UObject_NamePrivate));
}

inline std::string obj_class(uintptr_t obj) {
    return obj_name(mem::read<uintptr_t>(obj + O.UObject_ClassPrivate));
}

inline uintptr_t world() { return mem::read<uintptr_t>(O.GWorld); }

inline uintptr_t local_pc() {
    uintptr_t gi = mem::read<uintptr_t>(world() + O.UWorld_OwningGameInstance);
    uintptr_t lp = mem::read<uintptr_t>(mem::read<uintptr_t>(gi + O.UGameInstance_LocalPlayers));
    return mem::read<uintptr_t>(lp + O.ULocalPlayer_PlayerController);
}

inline uintptr_t local_pawn() {
    uintptr_t pc = local_pc();
    return pc ? mem::read<uintptr_t>(pc + O.APlayerController_AcknowledgedPawn) : 0;
}

inline bool read_camera(FMinimalViewInfo& out) {
    uintptr_t pc = local_pc();
    if (!pc) return false;
    uintptr_t cm = mem::read<uintptr_t>(pc + O.APlayerController_CameraManager);
    if (!cm) return false;
    out = mem::read<FMinimalViewInfo>(cm + O.APlayerCameraManager_Cache);
    return out.FOV > 1.f;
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
'@

# ---------------------------------------------------------------- config
$files['src/config.hpp'] = @'
#pragma once
#include <fstream>
#include <string>
#include <array>
#include "nlohmann/json.hpp"
#include "sdk.hpp"

struct Config {
    std::string process = "ROB RUN.exe";
    int menu_key{ VK_INSERT }, hide_key{ VK_F8 }, aim_key{ VK_XBUTTON2 }, trigger_key{ VK_XBUTTON1 };

    bool  esp{}, esp_self{}, esp_box{}, esp_head_dot{}, esp_skeleton{}, esp_name{},
          esp_weapon{}, esp_health{}, esp_distance{}, esp_snapline{}, esp_aimline{},
          esp_tags{}, esp_arrows{}, esp_teammates_off{};
    float esp_distance{ 400.f };
    int   esp_box_style{ 1 };
    bool  loot_esp{}, loot_labels{ true };
    float loot_distance{ 200.f }, loot_min_value{ 500.f };
    std::array<bool, 4> loot_cat{ true, true, true, true };
    bool  camera_esp{}, camera_zones{}, vehicle_esp{}, base_esp{}, grenade_esp{}, chams{};

    bool  aim{}, aim_visible_only{}, aim_humanize{}, aim_ease{}, aim_draw_fov{ true },
          aim_ignore_vehicle{};
    int   aim_mode{}, aim_priority{}, aim_bone{ -1 };
    std::array<int, 3> aim_roles{ 1, 1, 0 };
    float aim_fov{ 90.f }, aim_smooth{ 4.f }, aim_distance{ 150.f }, aim_hitchance{ 100.f },
          aim_predict{}, aim_jitter{ 0.06f }, aim_pause_chance{ 0.08f }, sensitivity{ 1.f };

    bool  trigger{};
    float trigger_radius{ 18.f }, trigger_hitchance{ 100.f };
    int   trigger_delay{ 60 };

    bool  no_recoil{}, no_spread{}, freecam{}, freecam_mouse{ true };
    float freecam_speed{ 40.f }, freecam_sens{ 0.12f };
    bool  fov_enable{}; float fov{ 110.f };
    bool  fullbright{}, no_fog{}; float brightness{ 3.f };
    bool  radar{}; float radar_range{ 200.f };
    int   local_team{};
    std::vector<int> bones{ 1, 2, 3, 8, 9 };

    void save(const char* p) const;
    void load(const char* p);
};
inline Config C;

NLOHMANN_DEFINE_TYPE_NON_INTRUSIVE_WITH_DEFAULT(Config,
    process, menu_key, hide_key, aim_key, trigger_key, esp, esp_self, esp_box,
    esp_head_dot, esp_skeleton, esp_name, esp_weapon, esp_health, esp_distance,
    esp_snapline, esp_aimline, esp_tags, esp_arrows, esp_teammates_off, esp_box_style,
    loot_esp, loot_labels, loot_distance, loot_min_value, loot_cat, camera_esp,
    camera_zones, vehicle_esp, base_esp, grenade_esp, chams, aim, aim_visible_only,
    aim_humanize, aim_ease, aim_draw_fov, aim_ignore_vehicle, aim_mode, aim_priority,
    aim_bone, aim_roles, aim_fov, aim_smooth, aim_distance, aim_hitchance, aim_predict,
    aim_jitter, aim_pause_chance, sensitivity, trigger, trigger_radius,
    trigger_hitchance, trigger_delay, no_recoil, no_spread, freecam, freecam_mouse,
    freecam_speed, freecam_sens, fov_enable, fov, fullbright, no_fog, brightness,
    radar, radar_range, local_team, bones)
inline void Config::save(const char* p) const {
    std::ofstream(p) << nlohmann::json(*this).dump(2);
}

inline void Config::load(const char* p) {
    std::ifstream f(p);
    if (f) nlohmann::json::parse(f).get_to(*this);
}

inline void load_offsets(const char* path) {
    std::ifstream f(path);
    if (!f) return;
    auto j = nlohmann::json::parse(f);
    auto S = [&](const char* k, uintptr_t& slot) {
        if (j.contains(k)) slot = j[k].get<uintptr_t>();
    };
    S("GWorld", O.GWorld); S("GObjects", O.GObjects); S("GNames", O.GNames);
    S("UObject_NamePrivate", O.UObject_NamePrivate);
    S("UObject_ClassPrivate", O.UObject_ClassPrivate);
    S("UWorld_PersistentLevel", O.UWorld_PersistentLevel);
    S("UWorld_OwningGameInstance", O.UWorld_OwningGameInstance);
    S("ULevel_Actors", O.ULevel_Actors);
    S("UGameInstance_LocalPlayers", O.UGameInstance_LocalPlayers);
    S("ULocalPlayer_PlayerController", O.ULocalPlayer_PlayerController);
    S("APlayerController_AcknowledgedPawn", O.APlayerController_AcknowledgedPawn);
    S("APlayerController_CameraManager", O.APlayerController_CameraManager);
    S("APlayerController_ControlRotation", O.APlayerController_ControlRotation);
    S("APlayerController_bIsInVehicle", O.APlayerController_bIsInVehicle);
    S("APlayerCameraManager_Cache", O.APlayerCameraManager_Cache);
    S("APlayerCameraManager_DefaultFOV", O.APlayerCameraManager_DefaultFOV);
    S("AActor_RootComponent", O.AActor_RootComponent);
    S("AActor_RecentlyRendered", O.AActor_RecentlyRendered);
    S("AActor_Owner", O.AActor_Owner);
    S("USceneComponent_Location", O.USceneComponent_Location);
    S("USceneComponent_Velocity", O.USceneComponent_Velocity);
    S("USceneComponent_ComponentToWorld", O.USceneComponent_ComponentToWorld);
    S("APawn_PlayerState", O.APawn_PlayerState);
    S("APawn_Controller", O.APawn_Controller);
    S("APawn_HeldWeapon", O.APawn_HeldWeapon);
    S("APlayerState_PlayerName", O.APlayerState_PlayerName);
    S("APlayerState_Pawn", O.APlayerState_Pawn);
    S("APlayerState_TeamID", O.APlayerState_TeamID);
    S("APlayerState_Role", O.APlayerState_Role);
    S("ACharacter_Health", O.ACharacter_Health);
    S("ACharacter_MaxHealth", O.ACharacter_MaxHealth);
    S("ACharacter_bIsAiming", O.ACharacter_bIsAiming);
    S("USkinnedMeshComponent_BoneArray", O.USkinnedMeshComponent_BoneArray);
    S("AWeapon_Ammo", O.AWeapon_Ammo);
    S("AWeapon_Recoil", O.AWeapon_Recoil);
    S("AWeapon_Spread", O.AWeapon_Spread);
    S("ALoot_Value", O.ALoot_Value);
    S("ASecurityCamera_Yaw", O.ASecurityCamera_Yaw);
    S("ASecurityCamera_FOV", O.ASecurityCamera_FOV);
    S("AHomestead_RaidState", O.AHomestead_RaidState);
    S("APostProcessVolume_Settings", O.APostProcessVolume_Settings);
    S("APostProcessVolume_bUnbound", O.APostProcessVolume_bUnbound);
    S("FPostProcess_ExposureMin", O.FPostProcess_ExposureMin);
    S("FPostProcess_ExposureMax", O.FPostProcess_ExposureMax);
    S("FPostProcess_bOverrideExposureMin", O.FPostProcess_bOverrideExposureMin);
    S("FPostProcess_bOverrideExposureMax", O.FPostProcess_bOverrideExposureMax);
    S("AHeightFog_FogDensity", O.AHeightFog_FogDensity);
    S("UPrimitiveComponent_bRenderCustomDepth", O.UPrimitiveComponent_bRenderCustomDepth);
    S("UPrimitiveComponent_CustomDepthValue", O.UPrimitiveComponent_CustomDepthValue);
}
'@

# ---------------------------------------------------------------- world
$files['src/world.hpp'] = @'
#pragma once
#include "config.hpp"
#include <array>
#include <mutex>
#include <vector>

struct Skeleton { std::array<FVector, 32> pts; int n{}; };

struct Entity {
    uintptr_t actor{}, mesh{};
    FVector pos{}, vel{}, head{};
    std::string name, weapon, cls;
    int role{ -1 }, team{};
    float health{ 100.f }, max_health{ 100.f }, distance{};
    bool is_local{}, visible{}, aiming_at_me{}, reloading{}, in_vehicle{};
    Skeleton skel;
};

struct Loot { uintptr_t actor{}; FVector pos{}; std::string cls, label; float distance{}, value{}; int category{}; };
struct Vehicle { uintptr_t actor{}; FVector pos{}; std::string name, cls; float distance{}, speed{}; };
struct Camera { uintptr_t actor{}; FVector pos{}; float yaw{}, fov{}, distance{}; };
struct Base { uintptr_t actor{}; FVector pos{}; int raid_state{}; float distance{}; };
struct Grenade { FVector pos{}, vel{}; };

inline std::vector<Entity>  g_entities;
inline std::vector<Loot>    g_loot;
inline std::vector<Vehicle> g_vehicles;
inline std::vector<Camera>  g_cameras;
inline std::vector<Base>    g_bases;
inline std::vector<Grenade> g_grenades;
inline std::mutex           g_mtx;
inline uintptr_t            g_local_pawn{};
inline FRotator             g_local_rot{};

struct Block { std::array<uint8_t, 0x800> b{}; bool ok{}; };

inline bool grab(uintptr_t a, Block& out) {
    if (!a) return false;
    out.ok = ReadProcessMemory(mem::g_h, (void*)a, out.b.data(), out.b.size(), nullptr);
    return out.ok;
}
template <class T> inline T at(const Block& b, uintptr_t off) {
    T v{};
    if (off + sizeof(T) <= b.b.size()) memcpy(&v, b.b.data() + off, sizeof(T));
    return v;
}

inline bool is_class(const std::string& c, std::initializer_list<const char*> keys) {
    for (auto k : keys) if (c.find(k) != std::string::npos) return true;
    return false;
}

inline void build_skeleton(uintptr_t mesh, const std::vector<int>& bones, Skeleton& out) {
    out.n = 0;
    if (!mesh || !O.USkinnedMeshComponent_BoneArray) return;
    FTransform c2w = mem::read<FTransform>(mesh + O.USceneComponent_ComponentToWorld);
    uintptr_t arr = mem::read<uintptr_t>(mesh + O.USkinnedMeshComponent_BoneArray);
    if (!arr) return;
    for (int bi : bones) {
        if (out.n >= 32) break;
        FTransform bt = mem::read<FTransform>(arr + (uintptr_t)bi * 0x30);
        out.pts[out.n++] = xform(c2w, bt.Trans);
    }
}

inline void update_world() {
    std::vector<Entity> ents; std::vector<Loot> loot; std::vector<Vehicle> veh;
    std::vector<Camera> cams; std::vector<Base> bases; std::vector<Grenade> nades;

    uintptr_t w = world();
    uintptr_t me = local_pawn();
    g_local_pawn = me;
    if (!w) return;

    FMinimalViewInfo cam{};
    if (!read_camera(cam)) return;
    g_local_rot = cam.Rot;

    uintptr_t pc = local_pc();
    if (pc && O.APlayerController_ControlRotation)
        g_local_rot = mem::read<FRotator>(pc + O.APlayerController_ControlRotation);

    uintptr_t level = mem::read<uintptr_t>(w + O.UWorld_PersistentLevel);
    TArray<uintptr_t> actors = mem::read<TArray<uintptr_t>>(level + O.ULevel_Actors);
    if (!actors.Data || actors.Num > 300000) return;
    auto buf = mem::read_buf((uintptr_t)actors.Data, actors.Num * sizeof(uintptr_t));
    auto list = (uintptr_t*)buf.data();

    for (int i = 0; i < actors.Num; ++i) {
        uintptr_t a = list[i];
        if (!a) continue;
        std::string cls = obj_class(a);
        if (cls.empty()) continue;

        if (is_class(cls, { "PostProcessVolume" })) {
            if (C.fullbright && O.APostProcessVolume_bUnbound) {
                mem::write<uint8_t>(a + O.APostProcessVolume_bUnbound, 1);
                if (O.FPostProcess_bOverrideExposureMin) mem::write<uint8_t>(a + O.FPostProcess_bOverrideExposureMin, 1);
                if (O.FPostProcess_bOverrideExposureMax) mem::write<uint8_t>(a + O.FPostProcess_bOverrideExposureMax, 1);
                if (O.FPostProcess_ExposureMin) mem::write<float>(a + O.FPostProcess_ExposureMin, C.brightness);
                if (O.FPostProcess_ExposureMax) mem::write<float>(a + O.FPostProcess_ExposureMax, C.brightness);
            }
            continue;
        }
        if (is_class(cls, { "HeightFog" }) && C.no_fog && O.AHeightFog_FogDensity) {
            mem::write<float>(a + O.AHeightFog_FogDensity, 0.f);
            continue;
        }
        if (is_class(cls, { "Loot", "Bag", "Container", "CashCharger", "LootSpot", "Cargo" })) {
            Block b; if (!grab(a, b)) continue;
            uintptr_t root = at<uintptr_t>(b, O.AActor_RootComponent);
            if (!root) continue;
            Loot l{}; l.actor = a; l.cls = cls; l.label = cls;
            l.pos = mem::read<FVector>(root + O.USceneComponent_Location);
            l.distance = len(sub(l.pos, cam.Loc)) / 100.f;
            l.value = O.ALoot_Value ? at<float>(b, O.ALoot_Value) : 0.f;
            l.category = is_class(cls, { "Cash", "Charger" }) ? 1
                       : is_class(cls, { "Weapon", "Ammo", "Armor" }) ? 2
                       : is_class(cls, { "Bag", "Cargo" }) ? 3 : 0;
            loot.push_back(l);
            continue;
        }
        if (is_class(cls, { "SecurityCamera", "CCTV" })) {
            Block b; if (!grab(a, b)) continue;
            uintptr_t root = at<uintptr_t>(b, O.AActor_RootComponent);
            if (!root) continue;
            Camera c{}; c.actor = a;
            c.pos = mem::read<FVector>(root + O.USceneComponent_Location);
            c.distance = len(sub(c.pos, cam.Loc)) / 100.f;
            c.yaw = O.ASecurityCamera_Yaw ? at<float>(b, O.ASecurityCamera_Yaw) : 0.f;
            c.fov = O.ASecurityCamera_FOV ? at<float>(b, O.ASecurityCamera_FOV) : 60.f;
            cams.push_back(c);
            continue;
        }
        if (is_class(cls, { "Vehicle", "Car", "Truck", "Bike" })) {
            Block b; if (!grab(a, b)) continue;
            uintptr_t root = at<uintptr_t>(b, O.AActor_RootComponent);
            if (!root) continue;
            Vehicle v{}; v.actor = a; v.cls = cls; v.name = obj_name(a);
            v.pos = mem::read<FVector>(root + O.USceneComponent_Location);
            v.distance = len(sub(v.pos, cam.Loc)) / 100.f;
            v.speed = len(mem::read<FVector>(root + O.USceneComponent_Velocity)) / 100.f;
            veh.push_back(v);
            continue;
        }
        if (is_class(cls, { "Homestead", "Plot" })) {
            Block b; if (!grab(a, b)) continue;
            uintptr_t root = at<uintptr_t>(b, O.AActor_RootComponent);
            if (!root) continue;
            Base bb{}; bb.actor = a;
            bb.pos = mem::read<FVector>(root + O.USceneComponent_Location);
            bb.distance = len(sub(bb.pos, cam.Loc)) / 100.f;
            bb.raid_state = O.AHomestead_RaidState ? at<int>(b, O.AHomestead_RaidState) : 0;
            bases.push_back(bb);
            continue;
        }
        if (cls.find("Grenade") != std::string::npos) {
            Block b; if (!grab(a, b)) continue;
            uintptr_t root = at<uintptr_t>(b, O.AActor_RootComponent);
            if (!root) continue;
            Grenade g{};
            g.pos = mem::read<FVector>(root + O.USceneComponent_Location);
            g.vel = mem::read<FVector>(root + O.USceneComponent_Velocity);
            nades.push_back(g);
            continue;
        }
        if (!is_class(cls, { "Character", "Pawn" })) continue;

        Block b; if (!grab(a, b)) continue;
        uintptr_t state = at<uintptr_t>(b, O.APawn_PlayerState);
        if (!state) continue;
        uintptr_t root = at<uintptr_t>(b, O.AActor_RootComponent);
        if (!root) continue;

        Entity e{};
        e.actor = a; e.cls = cls;
        e.pos = mem::read<FVector>(root + O.USceneComponent_Location);
        e.vel = mem::read<FVector>(root + O.USceneComponent_Velocity);
        e.head = { e.pos.X, e.pos.Y, e.pos.Z + 68.f };
        e.distance = len(sub(e.pos, cam.Loc)) / 100.f;
        e.is_local = (a == me);
        e.visible = O.AActor_RecentlyRendered ? (at<uint8_t>(b, O.AActor_RecentlyRendered) & 1) != 0 : true;
        e.health = O.ACharacter_Health ? at<float>(b, O.ACharacter_Health) : 100.f;
        e.max_health = O.ACharacter_MaxHealth ? at<float>(b, O.ACharacter_MaxHealth) : 100.f;
        e.aiming_at_me = O.ACharacter_bIsAiming ? (at<uint8_t>(b, O.ACharacter_bIsAiming) & 1) != 0 : false;

        uintptr_t epc = O.APawn_Controller ? at<uintptr_t>(b, O.APawn_Controller) : 0;
        if (epc && O.APlayerController_bIsInVehicle)
            e.in_vehicle = mem::read<uint8_t>(epc + O.APlayerController_bIsInVehicle) != 0;

        Block sb; if (grab(state, sb)) {
            e.name = fname(mem::read<uintptr_t>(O.GNames), at<int32_t>(sb, O.APlayerState_PlayerName));
            e.role = O.APlayerState_Role ? at<int32_t>(sb, O.APlayerState_Role) : -1;
            e.team = O.APlayerState_TeamID ? at<int32_t>(sb, O.APlayerState_TeamID) : 0;
        }
        uintptr_t wpn = O.APawn_HeldWeapon ? at<uintptr_t>(b, O.APawn_HeldWeapon) : 0;
        if (wpn) {
            e.weapon = obj_name(wpn);
            if (O.AWeapon_Ammo) {
                Block wb; if (grab(wpn, wb)) e.reloading = at<int32_t>(wb, O.AWeapon_Ammo) == 0;
            }
        }
        if (e.health <= 0.f) continue;

        if (C.esp_skeleton) {
            e.mesh = mem::read<uintptr_t>(a + 0x2A0);
            if (e.mesh) build_skeleton(e.mesh, C.bones, e.skel);
        }
        if (C.chams && O.UPrimitiveComponent_bRenderCustomDepth) {
            uintptr_t mesh = mem::read<uintptr_t>(a + 0x2A0);
            if (mesh) {
                mem::write<uint8_t>(mesh + O.UPrimitiveComponent_bRenderCustomDepth, 1);
                if (O.UPrimitiveComponent_CustomDepthValue)
                    mem::write<uint8_t>(mesh + O.UPrimitiveComponent_CustomDepthValue, 5);
            }
        }
        ents.push_back(e);
    }

    std::lock_guard lk(g_mtx);
    g_entities = std::move(ents);
    g_loot = std::move(loot);
    g_vehicles = std::move(veh);
    g_cameras = std::move(cams);
    g_bases = std::move(bases);
    g_grenades = std::move(nades);
}
'@

# ---------------------------------------------------------------- cheat.hpp
$files['src/cheat.hpp'] = @'
#pragma once
#include "config.hpp"
#include "world.hpp"
#include "imgui.h"
#include <algorithm>
#include <cmath>

inline FVector g_local_pos() {
    if (!g_local_pawn || !O.AActor_RootComponent) return {};
    uintptr_t root = mem::read<uintptr_t>(g_local_pawn + O.AActor_RootComponent);
    return root ? mem::read<FVector>(root + O.USceneComponent_Location) : FVector{};
}

void draw_world();
void run_aim();
void run_trigger();
void run_misc();
'@

# ---------------------------------------------------------------- cheat.cpp
$files['src/cheat.cpp'] = @'
#include "cheat.hpp"

void apply_misc_tick() {
    // reserved: per-frame writes shared by threads
}
'@

# ---------------------------------------------------------------- esp2
$files['src/esp2.cpp'] = @'
#include "cheat.hpp"

static void line(ImDrawList* d, FVector2 a, FVector2 b, ImU32 c, float t) {
    d->AddLine({ a.X, a.Y }, { b.X, b.Y }, c, t);
}

static ImU32 role_col(const Entity& e) {
    if (e.is_local) return IM_COL32(90, 255, 120, 230);
    switch (e.role) {
    case 1:  return IM_COL32(80, 160, 255, 230);
    case 2:  return IM_COL32(255, 80, 80, 230);
    default: return IM_COL32(225, 225, 225, 200);
    }
}

void draw_world() {
    RECT r; GetClientRect(GetForegroundWindow(), &r);
    float sw = (float)r.right, sh = (float)r.bottom;
    auto d = ImGui::GetBackgroundDrawList();
    FMinimalViewInfo cam{};
    if (!read_camera(cam)) return;

    if (C.aim && C.aim_draw_fov)
        d->AddCircle({ sw / 2, sh / 2 }, C.aim_fov, IM_COL32(255, 255, 255, 90), 64, 1.f);

    std::lock_guard lk(g_mtx);

    if (C.esp) for (auto& e : g_entities) {
        if (e.is_local && !C.esp_self) continue;
        if (C.esp_teammates_off && e.team && e.team == C.local_team) continue;
        if (e.distance > C.esp_distance) continue;

        FVector2 feet{}, head{};
        if (!w2s(e.pos, cam, sw, sh, feet)) continue;
        if (!w2s({ e.pos.X, e.pos.Y, e.pos.Z + 180.f }, cam, sw, sh, head)) continue;
        float h = feet.Y - head.Y;
        if (h < 5.f) continue;
        float w = h * 0.42f;
        ImU32 col = role_col(e);

        if (C.esp_box && C.esp_box_style == 1)
            d->AddRect({ feet.X - w / 2, head.Y }, { feet.X + w / 2, feet.Y }, col, 0.f, (ImDrawFlags)0, 1.4f);
        else if (C.esp_box && C.esp_box_style == 2) {
            float cw = w * 0.28f, ch = h * 0.22f;
            line(d, { feet.X - w / 2, head.Y }, { feet.X - w / 2 + cw, head.Y }, col, 1.4f);
            line(d, { feet.X - w / 2, head.Y }, { feet.X - w / 2, head.Y + ch }, col, 1.4f);
            line(d, { feet.X + w / 2, head.Y }, { feet.X + w / 2 - cw, head.Y }, col, 1.4f);
            line(d, { feet.X + w / 2, head.Y }, { feet.X + w / 2, head.Y + ch }, col, 1.4f);
            line(d, { feet.X - w / 2, feet.Y }, { feet.X - w / 2 + cw, feet.Y }, col, 1.4f);
            line(d, { feet.X - w / 2, feet.Y }, { feet.X - w / 2, feet.Y - ch }, col, 1.4f);
            line(d, { feet.X + w / 2, feet.Y }, { feet.X + w / 2 - cw, feet.Y }, col, 1.4f);
            line(d, { feet.X + w / 2, feet.Y }, { feet.X + w / 2, feet.Y - ch }, col, 1.4f);
        }
        if (C.esp_head_dot) d->AddCircleFilled({ head.X, head.Y }, 2.8f, col);
        if (C.esp_skeleton && e.skel.n > 1)
            for (int i = 1; i < e.skel.n; ++i) {
                FVector2 a{}, b{};
                if (!w2s(e.skel.pts[i - 1], cam, sw, sh, a)) continue;
                if (!w2s(e.skel.pts[i], cam, sw, sh, b)) continue;
                line(d, a, b, col, 1.2f);
            }
        if (C.esp_health) {
            float f = std::clamp(e.health / (e.max_health > 0.f ? e.max_health : 100.f), 0.f, 1.f);
            d->AddRectFilled({ feet.X - w / 2 - 6, head.Y }, { feet.X - w / 2 - 3, feet.Y }, IM_COL32(0, 0, 0, 170));
            d->AddRectFilled({ feet.X - w / 2 - 6, feet.Y - h * f }, { feet.X - w / 2 - 3, feet.Y },
                f > .6f ? IM_COL32(0, 220, 80, 220) : f > .3f ? IM_COL32(240, 200, 0, 220) : IM_COL32(230, 40, 40, 220));
        }
        if (C.esp_snapline) line(d, { sw / 2, sh }, feet, col, 1.f);
        if (C.esp_aimline) {
            FVector2 s{};
            if (w2s(e.head, cam, sw, sh, s)) line(d, { sw / 2, sh / 2 }, s, col, 0.8f);
        }

        char buf[192];
        float ty = head.Y - 14.f;
        if (C.esp_name) { snprintf(buf, sizeof buf, "%s", e.name.c_str()); d->AddText({ feet.X - w / 2, ty }, col, buf); ty -= 13.f; }
        if (C.esp_weapon && !e.weapon.empty()) { snprintf(buf, sizeof buf, "%s", e.weapon.c_str()); d->AddText({ feet.X - w / 2, ty }, col, buf); ty -= 13.f; }
        if (C.esp_tags) {
            if (e.aiming_at_me) { d->AddText({ feet.X - w / 2, ty }, IM_COL32(255, 210, 60, 255), "AIMING AT YOU"); ty -= 13.f; }
            if (e.reloading) { d->AddText({ feet.X - w / 2, ty }, IM_COL32(140, 220, 255, 255), "RELOADING"); ty -= 13.f; }
            if (e.in_vehicle) { d->AddText({ feet.X - w / 2, ty }, IM_COL32(200, 200, 200, 255), "IN VEHICLE"); ty -= 13.f; }
        }
        if (C.esp_distance) { snprintf(buf, sizeof buf, "%.0fm", e.distance); d->AddText({ feet.X - w / 2, feet.Y + 2 }, col, buf); }

        if (C.esp_arrows && (feet.X < 0 || feet.X > sw || feet.Y < 0 || feet.Y > sh)) {
            FVector2 dir = { feet.X - sw / 2, feet.Y - sh / 2 };
            float l = std::hypotf(dir.X, dir.Y);
            if (l < 1.f) continue;
            dir.X /= l; dir.Y /= l;
            float m = std::min(sw, sh) * 0.42f;
            d->AddCircleFilled({ sw / 2 + dir.X * m, sh / 2 + dir.Y * m }, 4.f, col);
        }
    }

    if (C.loot_esp) for (auto& l : g_loot) {
        if (l.distance > C.loot_distance || l.value < C.loot_min_value) continue;
        if (!C.loot_cat[l.category]) continue;
        FVector2 s{};
        if (!w2s(l.pos, cam, sw, sh, s)) continue;
        ImU32 c = l.value >= 25000 ? IM_COL32(255, 60, 200, 240)
                : l.value >= 10000 ? IM_COL32(255, 170, 40, 230)
                : l.value >= 1000 ? IM_COL32(240, 230, 90, 220)
                : IM_COL32(200, 200, 200, 190);
        d->AddCircleFilled({ s.X, s.Y }, 2.5f, c);
        if (C.loot_labels) {
            char b[192];
            if (l.value > 0) snprintf(b, sizeof b, "%s $%.0f %.0fm", l.label.c_str(), l.value, l.distance);
            else snprintf(b, sizeof b, "%s %.0fm", l.label.c_str(), l.distance);
            d->AddText({ s.X + 5, s.Y - 6 }, c, b);
        }
    }

    if (C.camera_esp) for (auto& c : g_cameras) {
        FVector2 s{};
        if (!w2s(c.pos, cam, sw, sh, s)) continue;
        d->AddCircle({ s.X, s.Y }, 5.f, IM_COL32(255, 120, 0, 230), 0, 1.6f);
        if (C.camera_zones) {
            FVector2 a{}, b{};
            FVector p1 = add(c.pos, { cosf((c.yaw - c.fov / 2) * 0.01745f) * 900.f, sinf((c.yaw - c.fov / 2) * 0.01745f) * 900.f, -120.f });
            FVector p2 = add(c.pos, { cosf((c.yaw + c.fov / 2) * 0.01745f) * 900.f, sinf((c.yaw + c.fov / 2) * 0.01745f) * 900.f, -120.f });
            if (w2s(p1, cam, sw, sh, a) && w2s(p2, cam, sw, sh, b)) {
                line(d, s, a, IM_COL32(255, 120, 0, 110), 1.f);
                line(d, s, b, IM_COL32(255, 120, 0, 110), 1.f);
                line(d, a, b, IM_COL32(255, 120, 0, 70), 1.f);
            }
        }
        char b2[64];
        snprintf(b2, sizeof b2, "CAM %.0fm", c.distance);
        d->AddText({ s.X + 7, s.Y - 6 }, IM_COL32(255, 140, 30, 230), b2);
    }

    if (C.vehicle_esp) for (auto& v : g_vehicles) {
        FVector2 s{};
        if (!w2s(v.pos, cam, sw, sh, s)) continue;
        char b[128];
        snprintf(b, sizeof b, "%s %.0fkm/h %.0fm", v.name.c_str(), v.speed * 3.6f, v.distance);
        d->AddText({ s.X, s.Y }, IM_COL32(120, 220, 255, 220), b);
    }
    if (C.base_esp) for (auto& bb : g_bases) {
        FVector2 s{};
        if (!w2s(bb.pos, cam, sw, sh, s)) continue;
        char b[96];
        snprintf(b, sizeof b, "BASE %.0fm", bb.distance);
        d->AddText({ s.X, s.Y }, IM_COL32(190, 140, 255, 220), b);
    }
    if (C.grenade_esp) for (auto& g : g_grenades) {
        FVector2 s{};
        if (!w2s(g.pos, cam, sw, sh, s)) continue;
        d->AddCircle({ s.X, s.Y }, 6.f, IM_COL32(255, 60, 60, 240), 0, 1.8f);
        FVector p = g.pos, v = g.vel;
        for (int i = 0; i < 24; ++i) {
            FVector2 a{}, b{};
            if (!w2s(p, cam, sw, sh, a)) break;
            v.Z -= 29.4f;
            p = add(p, { v.X * 0.03f, v.Y * 0.03f, v.Z * 0.03f });
            if (!w2s(p, cam, sw, sh, b)) break;
            line(d, a, b, IM_COL32(255, 60, 60, 120), 1.f);
        }
    }

    if (C.radar) {
        FVector2 o = { sw - 130.f, sh - 130.f };
        float rad = 100.f;
        d->AddCircle({ o.X, o.Y }, rad, IM_COL32(255, 255, 255, 70), 48, 1.f);
        d->AddCircleFilled({ o.X, o.Y }, 2.f, IM_COL32(255, 255, 255, 200));
        FVector lp = g_local_pos();
        for (auto& e : g_entities) {
            if (e.is_local || e.distance > C.radar_range) continue;
            float ang = atan2f(e.pos.Y - lp.Y, e.pos.X - lp.X) * 57.29578f - g_local_rot.Yaw;
            float rr = (e.distance / C.radar_range) * rad;
            float ra = (ang - 90.f) * 0.01745f;
            d->AddCircleFilled({ o.X + cosf(ra) * rr, o.Y + sinf(ra) * rr }, 3.f, role_col(e));
        }
    }
}
'@

# ---------------------------------------------------------------- aim2
$files['src/aim2.cpp'] = @'
#include "cheat.hpp"
#include <random>

static std::mt19937 rng{ std::random_device{}() };
static float rnd(float a, float b) { return std::uniform_real_distribution<float>(a, b)(rng); }
static bool  roll(float pct) { return std::uniform_real_distribution<float>(0, 100)(rng) < pct; }

static void send_rel(float dx, float dy) {
    INPUT i{};
    i.type = INPUT_MOUSE;
    i.mi.dwFlags = MOUSEEVENTF_MOVE;
    i.mi.dx = (LONG)lroundf(dx);
    i.mi.dy = (LONG)lroundf(dy);
    SendInput(1, &i, sizeof i);
}
static void click(bool down) {
    INPUT i{};
    i.type = INPUT_MOUSE;
    i.mi.dwFlags = down ? MOUSEEVENTF_LEFTDOWN : MOUSEEVENTF_LEFTUP;
    SendInput(1, &i, sizeof i);
}

struct Pick { Entity e{}; FVector2 scr{}; float px{ FLT_MAX }; FVector aim{}; };

static bool pick_target(Pick& out) {
    FMinimalViewInfo cam{};
    if (!read_camera(cam)) return false;
    RECT r; GetClientRect(GetForegroundWindow(), &r);
    float sw = (float)r.right, sh = (float)r.bottom;

    std::lock_guard lk(g_mtx);
    for (auto& e : g_entities) {
        if (e.is_local) continue;
        if (e.role >= 0 && e.role < 3 && !C.aim_roles[e.role]) continue;
        if (e.distance > C.aim_distance) continue;
        if (C.aim_visible_only && !e.visible) continue;
        if (C.aim_ignore_vehicle && e.in_vehicle) continue;

        FVector aim = e.head;
        if (C.aim_bone >= 0 && C.aim_bone < e.skel.n) aim = e.skel.pts[C.aim_bone];
        if (C.aim_predict > 0.f)
            aim = add(aim, { e.vel.X * C.aim_predict, e.vel.Y * C.aim_predict, e.vel.Z * C.aim_predict });

        FVector2 s{};
        if (!w2s(aim, cam, sw, sh, s)) continue;
        float px = std::hypotf(s.X - sw / 2, s.Y - sh / 2);
        if (px > C.aim_fov) continue;

        float score = C.aim_priority == 1 ? e.distance : C.aim_priority == 2 ? e.health : px;
        if (score < out.px) { out.e = e; out.scr = s; out.px = score; out.aim = aim; }
    }
    return out.px < FLT_MAX;
}

void run_aim() {
    bool held = (GetAsyncKeyState(C.aim_key) & 0x8000) != 0;
    if (!C.aim || !held) return;
    Pick p;
    if (!pick_target(p)) return;
    if (!roll(C.aim_hitchance)) return;

    if (C.aim_mode == 0) {
        RECT r; GetClientRect(GetForegroundWindow(), &r);
        float sw = (float)r.right, sh = (float)r.bottom;
        float dx = (p.scr.X - sw / 2) / C.aim_smooth;
        float dy = (p.scr.Y - sh / 2) / C.aim_smooth;
        if (fabsf(dx) + fabsf(dy) < 1.f) return;
        if (C.aim_humanize && rnd(0, 1) < C.aim_pause_chance) return;
        float j = 1.f + rnd(-C.aim_jitter, C.aim_jitter);
        if (C.aim_ease) j *= 0.35f + 0.65f * std::clamp(p.px / (C.aim_fov + 1.f), 0.f, 1.f);
        send_rel(dx * j / C.sensitivity, dy * j / C.sensitivity);
        return;
    }

    uintptr_t pc = local_pc();
    if (!pc) return;
    FVector from = g_local_pos();
    if (C.aim_mode == 1) {
        FRotator cur = mem::read<FRotator>(pc + O.APlayerController_ControlRotation);
        FRotator want = rot_to(from, p.aim);
        float f = std::clamp(1.f / C.aim_smooth, 0.05f, 1.f);
        mem::write<FRotator>(pc + O.APlayerController_ControlRotation,
            { cur.Pitch + (want.Pitch - cur.Pitch) * f, cur.Yaw + (want.Yaw - cur.Yaw) * f, 0.f });
    } else {
        mem::write<FRotator>(pc + O.APlayerController_ControlRotation, rot_to(from, p.aim));
    }
}

void run_trigger() {
    if (!C.trigger || !(GetAsyncKeyState(C.trigger_key) & 0x8000)) return;
    Pick p;
    if (!pick_target(p)) return;
    RECT r; GetClientRect(GetForegroundWindow(), &r);
    float sw = (float)r.right, sh = (float)r.bottom;
    if (std::hypotf(p.scr.X - sw / 2, p.scr.Y - sh / 2) > C.trigger_radius) return;
    if (!roll(C.trigger_hitchance)) return;

    static ULONGLONG last{};
    ULONGLONG now = GetTickCount64();
    if (now - last < (ULONGLONG)C.trigger_delay) return;
    last = now;
    click(true);
    Sleep(20);
    click(false);
}
'@

# ---------------------------------------------------------------- misc2
$files['src/misc2.cpp'] = @'
#include "cheat.hpp"

static FVector  fc_pos{};
static FRotator fc_rot{};
static bool     fc_on{};
static FMinimalViewInfo fc_base{};
static POINT    fc_last{};

void run_misc() {
    uintptr_t me = g_local_pawn;

    static uintptr_t last_wpn{};
    static float last_rec{ -1.f }, last_spr{ -1.f };
    if ((C.no_recoil || C.no_spread) && me && O.APawn_HeldWeapon) {
        uintptr_t w = mem::read<uintptr_t>(me + O.APawn_HeldWeapon);
        if (w) {
            if (C.no_recoil && O.AWeapon_Recoil) mem::write<float>(w + O.AWeapon_Recoil, 0.f);
            if (C.no_spread && O.AWeapon_Spread) mem::write<float>(w + O.AWeapon_Spread, 0.f);
            last_wpn = w;
        }
    } else { last_rec = last_spr = -1.f; last_wpn = 0; }

    static float applied{ -1.f };
    if (C.fov_enable && C.fov != applied) {
        uintptr_t pc = local_pc();
        if (pc) {
            uintptr_t cm = mem::read<uintptr_t>(pc + O.APlayerController_CameraManager);
            if (cm && O.APlayerCameraManager_DefaultFOV) {
                mem::write<float>(cm + O.APlayerCameraManager_DefaultFOV, C.fov);
                applied = C.fov;
            }
        }
    }

    if (C.freecam && !fc_on) {
        FMinimalViewInfo cam{};
        if (read_camera(cam)) {
            fc_pos = cam.Loc;
            fc_rot = cam.Rot;
            fc_base = cam;
            fc_on = true;
            GetCursorPos(&fc_last);
        }
    }
    if (!C.freecam) fc_on = false;
    if (!fc_on) return;

    POINT p{};
    GetCursorPos(&p);
    if (C.freecam_mouse) {
        fc_rot.Yaw += (p.x - fc_last.x) * C.freecam_sens;
        fc_rot.Pitch = std::clamp(fc_rot.Pitch - (p.y - fc_last.y) * C.freecam_sens, -89.f, 89.f);
    }
    fc_last = p;

    FVector f = fwd_from(fc_rot);
    FVector rg = fwd_from({ 0.f, fc_rot.Yaw + 90.f, 0.f });
    float s = C.freecam_speed;
    if (GetAsyncKeyState('W')) fc_pos = add(fc_pos, { f.X * s, f.Y * s, f.Z * s });
    if (GetAsyncKeyState('S')) fc_pos = sub(fc_pos, { f.X * s, f.Y * s, f.Z * s });
    if (GetAsyncKeyState('D')) fc_pos = add(fc_pos, { rg.X * s, rg.Y * s, 0.f });
    if (GetAsyncKeyState('A')) fc_pos = sub(fc_pos, { rg.X * s, rg.Y * s, 0.f });
    if (GetAsyncKeyState(VK_SPACE)) fc_pos.Z += s;
    if (GetAsyncKeyState(VK_LCONTROL)) fc_pos.Z -= s;

    uintptr_t pc = local_pc();
    if (!pc) return;
    uintptr_t cm = mem::read<uintptr_t>(pc + O.APlayerController_CameraManager);
    if (!cm) return;
    FMinimalViewInfo out = fc_base;
    out.Loc = fc_pos;
    out.Rot = fc_rot;
    if (C.fov_enable) out.FOV = C.fov;
    mem::write<FMinimalViewInfo>(cm + O.APlayerCameraManager_Cache, out);
}
'@

# ---------------------------------------------------------------- main
$files['src/main.cpp'] = @'
#include "cheat.hpp"
#include <d3d11.h>
#include <dwmapi.h>
#include <thread>
#include <chrono>

extern IMGUI_IMPL_API LRESULT ImGui_ImplWin32_WndProcHandler(HWND, UINT, WPARAM, LPARAM);
static ID3D11Device* dev{};
static ID3D11DeviceContext* ctx{};
static IDXGISwapChain* sc{};
static ID3D11RenderTargetView* rtv{};
static HWND hwnd{};
static bool running = true, hidden = false;

static const char* key_name(int vk) {
    static char b[32];
    switch (vk) {
    case VK_INSERT: return "Insert";
    case VK_DELETE: return "Delete";
    case VK_HOME: return "Home";
    case VK_XBUTTON2: return "Mouse4";
    case VK_XBUTTON1: return "Mouse5";
    case VK_F8: return "F8";
    default: snprintf(b, sizeof b, "VK 0x%X", vk); return b;
    }
}

static HWND game_hwnd() {
    HWND h = FindWindowW(L"UnrealWindow", nullptr);
    return h ? h : GetForegroundWindow();
}

LRESULT CALLBACK wndproc(HWND h, UINT m, WPARAM w, LPARAM l) {
    if (ImGui_ImplWin32_WndProcHandler(h, m, w, l)) return 1;
    if (m == WM_DESTROY) { running = false; PostQuitMessage(0); }
    return DefWindowProcW(h, m, w, l);
}

static void init_d3d(HWND h) {
    DXGI_SWAP_CHAIN_DESC sd{};
    sd.BufferCount = 2;
    sd.BufferDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
    sd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    sd.OutputWindow = h;
    sd.SampleDesc.Count = 1;
    sd.Windowed = TRUE;
    sd.SwapEffect = DXGI_SWAP_EFFECT_DISCARD;
    D3D11CreateDeviceAndSwapChain(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, 0, nullptr, 0,
        D3D11_SDK_VERSION, &sd, &sc, &dev, nullptr, &ctx);
    ID3D11Texture2D* bb{};
    sc->GetBuffer(0, __uuidof(ID3D11Texture2D), (void**)&bb);
    dev->CreateRenderTargetView(bb, nullptr, &rtv);
    bb->Release();
    MARGINS mg{ -1, -1, -1, -1 };
    DwmExtendFrameIntoClientArea(h, &mg);
}

static void menu() {
    ImGui::SetNextWindowSize({ 560, 640 }, ImGuiCond_FirstUseEver);
    ImGui::Begin("robrun");
    if (ImGui::BeginTabBar("tabs")) {
        if (ImGui::BeginTabItem("Visuals")) {
            ImGui::Checkbox("Master ESP", &C.esp);
            ImGui::SameLine(); ImGui::Checkbox("Self", &C.esp_self);
            ImGui::Checkbox("Box", &C.esp_box);
            ImGui::SameLine(); ImGui::SliderInt("Style", &C.esp_box_style, 1, 2);
            ImGui::Checkbox("Skeleton", &C.esp_skeleton);
            ImGui::SameLine(); ImGui::Checkbox("Head dot", &C.esp_head_dot);
            ImGui::Checkbox("Name", &C.esp_name);
            ImGui::SameLine(); ImGui::Checkbox("Weapon", &C.esp_weapon);
            ImGui::Checkbox("Health bar", &C.esp_health);
            ImGui::SameLine(); ImGui::Checkbox("Distance", &C.esp_distance);
            ImGui::Checkbox("Snapline", &C.esp_snapline);
            ImGui::SameLine(); ImGui::Checkbox("Aim line", &C.esp_aimline);
            ImGui::Checkbox("Tags", &C.esp_tags);
            ImGui::SameLine(); ImGui::Checkbox("Arrows", &C.esp_arrows);
            ImGui::Checkbox("Hide teammates", &C.esp_teammates_off);
            ImGui::SliderFloat("Max distance", &C.esp_distance, 20, 600);
            ImGui::Checkbox("Chams (custom depth)", &C.chams);
            ImGui::EndTabItem();
        }
        if (ImGui::BeginTabItem("Aim")) {
            ImGui::Checkbox("Aimbot", &C.aim);
            ImGui::Combo("Mode", &C.aim_mode, "Mouse\0Control rotation\0Silent\0");
            ImGui::Combo("Priority", &C.aim_priority, "Crosshair\0Distance\0Health\0");
            ImGui::SliderFloat("FOV", &C.aim_fov, 10, 400);
            ImGui::SliderFloat("Smooth", &C.aim_smooth, 1, 20);
            ImGui::SliderFloat("Max dist", &C.aim_distance, 20, 400);
            ImGui::SliderFloat("Hitchance", &C.aim_hitchance, 1, 100);
            ImGui::SliderFloat("Prediction", &C.aim_predict, 0.f, 0.25f);
            ImGui::SliderFloat("Jitter", &C.aim_jitter, 0.f, 0.3f);
            ImGui::SliderFloat("Pause chance", &C.aim_pause_chance, 0.f, 0.4f);
            ImGui::SliderInt("Bone (-1 = chest)", &C.aim_bone, -1, 31);
            ImGui::SliderFloat("Sensitivity", &C.sensitivity, 0.2f, 3.f);
            ImGui::Checkbox("Visible only", &C.aim_visible_only);
            ImGui::SameLine(); ImGui::Checkbox("Humanize", &C.aim_humanize);
            bool cops = C.aim_roles[1], robs = C.aim_roles[2], civ = C.aim_roles[0];
            if (ImGui::Checkbox("Cops", &cops)) C.aim_roles[1] = cops;
            ImGui::SameLine();
            if (ImGui::Checkbox("Robbers", &robs)) C.aim_roles[2] = robs;
            ImGui::SameLine();
            if (ImGui::Checkbox("Civs", &civ)) C.aim_roles[0] = civ;
            ImGui::Separator();
            ImGui::Checkbox("Triggerbot", &C.trigger);
            ImGui::SliderFloat("Trigger radius", &C.trigger_radius, 2, 60);
            ImGui::SliderInt("Trigger delay", &C.trigger_delay, 10, 300);
            ImGui::EndTabItem();
        }
        if (ImGui::BeginTabItem("World")) {
            ImGui::Checkbox("Loot ESP", &C.loot_esp);
            ImGui::SameLine(); ImGui::Checkbox("Labels", &C.loot_labels);
            ImGui::SliderFloat("Loot dist", &C.loot_distance, 20, 500);
            ImGui::SliderFloat("Min value $", &C.loot_min_value, 0, 50000);
            ImGui::Checkbox("Camera ESP", &C.camera_esp);
            ImGui::SameLine(); ImGui::Checkbox("Zones", &C.camera_zones);
            ImGui::Checkbox("Vehicle ESP", &C.vehicle_esp);
            ImGui::SameLine(); ImGui::Checkbox("Base ESP", &C.base_esp);
            ImGui::Checkbox("Grenade ESP", &C.grenade_esp);
            ImGui::Checkbox("Radar", &C.radar);
            ImGui::SliderFloat("Radar range", &C.radar_range, 50, 500);
            ImGui::EndTabItem();
        }
        if (ImGui::BeginTabItem("Misc")) {
            ImGui::Checkbox("No recoil", &C.no_recoil);
            ImGui::SameLine(); ImGui::Checkbox("No spread", &C.no_spread);
            ImGui::Checkbox("Freecam", &C.freecam);
            ImGui::SameLine(); ImGui::Checkbox("Mouse look", &C.freecam_mouse);
            ImGui::SliderFloat("Cam speed", &C.freecam_speed, 5, 200);
            ImGui::Checkbox("FOV changer", &C.fov_enable);
            ImGui::SliderFloat("FOV", &C.fov, 60, 140);
            ImGui::Checkbox("Fullbright", &C.fullbright);
            ImGui::SameLine(); ImGui::Checkbox("No fog", &C.no_fog);
            ImGui::SliderFloat("Brightness", &C.brightness, 0.5f, 10.f);
            ImGui::Separator();
            ImGui::Text("Menu: %s   Hide: %s", key_name(C.menu_key), key_name(C.hide_key));
            if (ImGui::Button("Save profile")) C.save("profile.json");
            ImGui::SameLine();
            if (ImGui::Button("Load profile")) C.load("profile.json");
            ImGui::EndTabItem();
        }
        ImGui::EndTabBar();
    }
    ImGui::End();
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
    SetProcessDPIAware();
    C.load("profile.json");
    load_offsets("offsets.json");

    std::wstring proc(C.process.begin(), C.process.end());
    if (!mem::attach(proc.c_str())) {
        MessageBoxW(0, L"Game not running. Start ROB RUN and load into a server first.",
                    L"robrun", MB_ICONERROR);
        return 1;
    }
    if (!O.GObjects) O.GObjects = mem::scan("48 8B 05 ?? ?? ?? ?? 48 8B 0C C8");
    if (!O.GNames) O.GNames = mem::scan("48 8B 0D ?? ?? ?? ?? 48 85 C9 74");
    if (!O.GWorld) O.GWorld = mem::scan("48 8B 05 ?? ?? ?? ?? 48 8B 88");
    if (!O.GObjects || !O.GNames || !O.GWorld) {
        MessageBoxW(0, L"Signatures failed. Run dump.exe to resolve offsets.",
                    L"robrun", MB_ICONERROR);
        return 1;
    }

    WNDCLASSEXW wc{ sizeof(wc) };
    wc.lpfnWndProc = wndproc;
    wc.hInstance = GetModuleHandleW(0);
    wc.lpszClassName = L"rbov";
    wc.hCursor = LoadCursor(0, IDC_ARROW);
    RegisterClassExW(&wc);

    HWND g = game_hwnd();
    RECT gr; GetClientRect(g, &gr);
    POINT tl{ 0, 0 }; ClientToScreen(g, &tl);
    hwnd = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TRANSPARENT | WS_EX_LAYERED,
        L"rbov", L"robrun", WS_POPUP, tl.x, tl.y, gr.right, gr.bottom, 0, 0, wc.hInstance, 0);
    SetLayeredWindowAttributes(hwnd, 0, 255, LWA_ALPHA);
    ShowWindow(hwnd, SW_SHOW);
    init_d3d(hwnd);

    IMGUI_CHECKVERSION();
    ImGui::CreateContext();
    ImGui::GetIO().IniFilename = nullptr;
    ImGui_ImplWin32_Init(hwnd);
    ImGui_ImplDX11_Init(dev, ctx);

    std::thread([] {
        SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
        while (running) {
            update_world();
            Sleep(8 + rand() % 3);
        }
    }).detach();

    std::thread([] {
        SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
        while (running) {
            run_aim();
            run_trigger();
            run_misc();
            Sleep(3 + rand() % 3);
        }
    }).detach();

    bool open = false;
    while (running) {
        MSG msg;
        while (PeekMessageW(&msg, 0, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        if (GetAsyncKeyState(C.menu_key) & 1) open = !open;
        if (GetAsyncKeyState(C.hide_key) & 1) hidden = !hidden;
        if (GetAsyncKeyState(VK_SNAPSHOT) & 1) hidden = true;

        if (IsWindow(g)) {
            POINT p{ 0, 0 }; ClientToScreen(g, &p);
            RECT r; GetClientRect(g, &r);
            SetWindowPos(hwnd, HWND_TOPMOST, p.x, p.y, r.right, r.bottom, SWP_NOACTIVATE);
        }
        LONG ex = GetWindowLongW(hwnd, GWL_EXSTYLE);
        SetWindowLongW(hwnd, GWL_EXSTYLE, open ? (ex & ~WS_EX_TRANSPARENT) : (ex | WS_EX_TRANSPARENT));

        ImGui_ImplDX11_NewFrame();
        ImGui_ImplWin32_NewFrame();
        ImGui::NewFrame();
        if (!hidden) draw_world();
        if (open) menu();
        ImGui::Render();

        const float clr[4]{ 0, 0, 0, 0 };
        ctx->OMSetRenderTargets(1, &rtv, nullptr);
        ctx->ClearRenderTargetView(rtv, clr);
        ImGui_ImplDX11_RenderDrawData(ImGui::GetDrawData());
        sc->Present(1, 0);
    }
    return 0;
}
'@

# ---------------------------------------------------------------- dump
$files['dump/dump.cpp'] = @'
#include "sdk.hpp"
#include <cstdio>
#include <cstring>

static constexpr uintptr_t FField_Name = 0x20;
static constexpr uintptr_t FProperty_Offset = 0x4C;
static constexpr uintptr_t UStruct_Child = 0x48;
static constexpr uintptr_t FField_Next = 0x18;

int main(int argc, char** argv) {
    if (!mem::attach(L"ROB RUN.exe")) { puts("game not running"); return 1; }

    O.GNames = mem::scan("48 8B 0D ?? ?? ?? ?? 48 85 C9 74");
    O.GObjects = mem::scan("48 8B 05 ?? ?? ?? ?? 48 8B 0C C8");
    O.GWorld = mem::scan("48 8B 05 ?? ?? ?? ?? 48 8B 88");
    printf("GNames=%p GObjects=%p GWorld=%p\n", (void*)O.GNames, (void*)O.GObjects, (void*)O.GWorld);
    if (!O.GObjects || !O.GNames) { puts("signatures failed - update them"); return 1; }

    uintptr_t data = mem::read<uintptr_t>(O.GObjects);
    int32_t num = mem::read<int32_t>(O.GObjects + 8);
    printf("objects=%d\n", num);
    if (!data || num <= 0) return 1;

    if (argc > 1 && !strcmp(argv[1], "--bones")) {
        for (int i = 0; i < num && i < 400000; ++i) {
            uintptr_t o = mem::read<uintptr_t>(data + i * 8);
            if (!o || obj_class(o) != "SkeletalMesh") continue;
            uintptr_t skel = mem::read<uintptr_t>(o + 0x2B0);
            uintptr_t arr = mem::read<uintptr_t>(skel + 0x10);
            int32_t cnt = mem::read<int32_t>(skel + 0x18);
            for (int b = 0; b < cnt; ++b)
                printf("%d = %s\n", b, fname(O.GNames, mem::read<int32_t>(arr + b * 0xC)).c_str());
            break;
        }
        return 0;
    }

    const char* want = argc > 1 ? argv[1] : "PlayerState";
    for (int i = 0; i < num && i < 400000; ++i) {
        uintptr_t obj = mem::read<uintptr_t>(data + i * 8);
        if (!obj) continue;
        std::string n = obj_name(obj);
        if (n.empty() || n.find(want) == std::string::npos) continue;
        printf("\n== %s (%p)\n", n.c_str(), (void*)obj);
        for (uintptr_t f = mem::read<uintptr_t>(obj + UStruct_Child); f; f = mem::read<uintptr_t>(f + FField_Next)) {
            std::string fn = fname(O.GNames, mem::read<int32_t>(f + FField_Name));
            int32_t off = mem::read<int32_t>(f + FProperty_Offset);
            if (!fn.empty()) printf("  +0x%X  %s\n", off, fn.c_str());
        }
    }
    return 0;
}
'@

# ---------------------------------------------------------------- spoof
$files['spoof/spoof.cpp'] = @'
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
            if (!RegQueryValueExW(k, L"NetCfgInstanceId", 0, &t, (BYTE*)id, &n) && !_wcsicmp(id, p->AdapterName)) {
                std::wstring m = rhex(6);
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
'@

# ---------------------------------------------------------------- offsets
$files['offsets.json'] = @'
{
  "GWorld": 0, "GObjects": 0, "GNames": 0,
  "UObject_NamePrivate": 32, "UObject_ClassPrivate": 16,
  "UWorld_PersistentLevel": 56, "UWorld_OwningGameInstance": 440,
  "ULevel_Actors": 160,
  "UGameInstance_LocalPlayers": 56, "ULocalPlayer_PlayerController": 48,
  "APlayerController_AcknowledgedPawn": 752, "APlayerController_CameraManager": 856,
  "APlayerController_ControlRotation": 672, "APlayerController_bIsInVehicle": 1000,
  "APlayerCameraManager_Cache": 6720, "APlayerCameraManager_DefaultFOV": 676,
  "AActor_RootComponent": 416, "AActor_RecentlyRendered": 712, "AActor_Owner": 400,
  "USceneComponent_Location": 296, "USceneComponent_Velocity": 464,
  "USceneComponent_ComponentToWorld": 576,
  "APawn_PlayerState": 664, "APawn_Controller": 696, "APawn_HeldWeapon": 0,
  "APlayerState_PlayerName": 808, "APlayerState_Pawn": 752, "APlayerState_TeamID": 760,
  "APlayerState_Role": 0,
  "ACharacter_Health": 0, "ACharacter_MaxHealth": 0, "ACharacter_bIsAiming": 0,
  "USkinnedMeshComponent_BoneArray": 1760,
  "AWeapon_Ammo": 0, "AWeapon_Recoil": 0, "AWeapon_Spread": 0,
  "ALoot_Value": 0,
  "ASecurityCamera_Yaw": 0, "ASecurityCamera_FOV": 0,
  "AHomestead_RaidState": 0,
  "APostProcessVolume_Settings": 0, "APostProcessVolume_bUnbound": 0,
  "FPostProcess_ExposureMin": 0, "FPostProcess_ExposureMax": 0,
  "FPostProcess_bOverrideExposureMin": 0, "FPostProcess_bOverrideExposureMax": 0,
  "AHeightFog_FogDensity": 0,
  "UPrimitiveComponent_bRenderCustomDepth": 0, "UPrimitiveComponent_CustomDepthValue": 0
}
'@

# ---------------------------------------------------------------- profile
$files['profile.json'] = @'
{
  "process": "ROB RUN.exe",
  "menu_key": 45, "hide_key": 119, "aim_key": 6, "trigger_key": 5,
  "esp": true, "esp_box": true, "esp_box_style": 1, "esp_name": true,
  "esp_weapon": true, "esp_health": true, "esp_distance": true,
  "esp_tags": true, "esp_arrows": true, "esp_snapline": false,
  "esp_distance": 250.0, "chams": false,
  "aim": true, "aim_mode": 0, "aim_priority": 0, "aim_fov": 70.0,
  "aim_smooth": 6.0, "aim_distance": 120.0, "aim_hitchance": 85.0,
  "aim_jitter": 0.08, "aim_pause_chance": 0.12, "aim_humanize": true,
  "aim_visible_only": true, "aim_roles": [0, 1, 1],
  "trigger": false, "trigger_radius": 18.0, "trigger_delay": 60,
  "no_recoil": true, "no_spread": true,
  "radar": false, "loot_esp": false,
  "bones": [1, 2, 3, 8, 9]
}
'@

# ---------------------------------------------------------------- build.bat
$files['build.bat'] = @'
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
'@

# ---------------------------------------------------------------- run.bat
$files['run.bat'] = @'
@echo off
setlocal
cd /d "%~dp0"
net session >nul 2>nul || (powershell -NoProfile -Command "Start-Process '%~f0' -Verb RunAs" & exit /b)
if not exist "out\robrun.exe" (echo run build.bat first & pause & exit /b 1)
pushd out
start "" robrun.exe
popd
echo launched - Insert opens the menu. Attach after you spawn.
timeout /t 5 >nul
'@

# ---------------------------------------------------------------- spoof.bat
$files['spoof.bat'] = @'
@echo off
setlocal
cd /d "%~dp0"
net session >nul 2>nul || (powershell -NoProfile -Command "Start-Process '%~f0' -Verb RunAs" & exit /b)
if not exist "out\spoof.exe" (echo run build.bat first & pause & exit /b 1)
pushd out
spoof.exe
popd
echo.
echo Reboot before launching ROB RUN.
pause
'@

# ---------------------------------------------------------------- README
$files['README.md'] = @'
# robrun

External ROB RUN cheat. No injection, no driver, no DX hook.

## Build
1. Visual Studio 2022 Build Tools with "Desktop development with C++"
2. cmake and git on PATH
3. `build.bat`

## Use
1. Launch ROB RUN, load into a server, set the game to **borderless windowed**
2. `out\robrun.exe`
3. `Insert` menu, `F8` hide overlay

## Offsets
Shipped values are UE5 defaults and mostly wrong for this build. Resolve them:

    out\dump.exe PlayerState
    out\dump.exe Character
    out\dump.exe --bones

Paste results into `out\offsets.json`, restart the cheat. Zero means "feature off",
so nothing crashes on a missing field.

Fields that are always game specific: APlayerState_Role, ACharacter_Health,
ACharacter_MaxHealth, ACharacter_bIsAiming, APawn_HeldWeapon, AWeapon_Ammo,
AWeapon_Recoil, AWeapon_Spread, ALoot_Value, camera/base/postprocess offsets.

## HWID
`spoof.bat` as admin, then reboot, then a fresh Steam account.
Covers MachineGuid, HwProfileGuid, hostname, volume serial, MAC.
SMBIOS UUID and disk serial need a driver.

## Limits
- Silent aim writes ControlRotation, it does not intercept shots
- Chams need the game to render a custom-depth pass
- Freecam races the engine camera and jitters while strafing
- Nothing here is permanently undetected
'@

# ---------------------------------------------------------------- enhancement
function RR-Edit($text, $find, $replace) {
    if (-not $text.Contains($find)) { throw "Patch target missing: $find" }
    return $text.Replace($find, $replace)
}

# Build/configuration fixes.
$t = $files['src/config.hpp']
$t = RR-Edit $t 'esp_weapon{}, esp_health{}, esp_distance{},' 'esp_weapon{}, esp_health{}, esp_distance_text{},'
$t = RR-Edit $t 'esp_health, esp_distance,' 'esp_health, esp_distance_text,'
$t = RR-Edit $t 'process, menu_key, hide_key, aim_key, trigger_key, esp,' 'esp,'
$rrSdk = $files['src/sdk.hpp']
$rrSdk = RR-Edit $rrSdk 'uintptr_t ACharacter_Health{}, ACharacter_MaxHealth{}, ACharacter_bIsAiming{};' 'uintptr_t ACharacter_Health{}, ACharacter_MaxHealth{}, ACharacter_bIsAiming{}, ACharacter_Mesh{};'
$files['src/sdk.hpp'] = $rrSdk
$files['src/config.hpp'] = $t

$t = $files['src/esp2.cpp']
$t = RR-Edit $t 'if (C.esp_distance) { snprintf' 'if (C.esp_distance_text) { snprintf'
$t = $t.Replace('GetClientRect(GetForegroundWindow(), &r);', 'GetClientRect(g_game_hwnd, &r);')
$files['src/esp2.cpp'] = $t

$t = $files['src/main.cpp']
$t = RR-Edit $t 'ImGui::SameLine(); ImGui::Checkbox("Distance", &C.esp_distance);' 'ImGui::SameLine(); ImGui::Checkbox("Distance", &C.esp_distance_text);'
$files['src/main.cpp'] = $t

$t = $files['profile.json']
$t = RR-Edit $t '"esp_weapon": true, "esp_health": true, "esp_distance": true,' '"esp_weapon": true, "esp_health": true, "esp_distance_text": true,'
$files['profile.json'] = $t

$t = $files['offsets.json']
$t = RR-Edit $t '"UObject_NamePrivate": 32' '"UObject_NamePrivate": 24'
$files['offsets.json'] = $t

# Correct UE structure layouts and FString names.
$t = $files['src/sdk.hpp']
$t = RR-Edit $t 'struct FTransform { FQuat Rot; char pad0[0xC]; FVector Trans; char pad1[0x4]; FVector Scale; };' 'struct alignas(16) FTransform { FQuat Rot; FVector Trans; char pad1[0x4]; FVector Scale; };'
$t = [regex]::Replace($t, '(?s)struct FMinimalViewInfo \{.*?\};', 'struct FMinimalViewInfo { FVector Loc; FRotator Rot; float FOV; };')
$t = RR-Edit $t 'return pc ? mem::read<uintptr_t>(pc + O.APlayerController_AcknowledgedPawn) : 0;' 'return pc && O.APlayerController_AcknowledgedPawn ? mem::read<uintptr_t>(pc + O.APlayerController_AcknowledgedPawn) : 0;'
$t = RR-Edit $t 'if (!cm) return false;' 'if (!cm || !O.APlayerController_CameraManager || !O.APlayerCameraManager_Cache) return false;'
$t = RR-Edit $t 'return out.FOV > 1.f;' 'return out.FOV > 1.f && out.FOV < 179.f;'
$t = RR-Edit $t 'inline uintptr_t world()' @'
inline std::string ue_string(uintptr_t a) {
    if (!a) return {};
    TArray<wchar_t> s = mem::read<TArray<wchar_t>>(a);
    if (!s.Data || s.Num <= 0 || s.Num > 1024) return {};
    std::wstring w((size_t)s.Num, L'\0');
    if (!ReadProcessMemory(mem::g_h, (void*)s.Data, w.data(), s.Num * sizeof(wchar_t), nullptr))
        return {};
    while (!w.empty() && w.back() == L'\0') w.pop_back();
    if (w.empty()) return {};
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    std::string out(n, 0);
    if (n) WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), out.data(), n, nullptr, nullptr);
    return out;
}

inline uintptr_t world()
'@
$files['src/sdk.hpp'] = $t

# Shared focus/panic state.
$t = $files['src/cheat.hpp']
$t = RR-Edit $t '#include <algorithm>' "#include <algorithm>`n#include <atomic>"
$t = RR-Edit $t 'void draw_world();' @'
inline std::atomic<bool> g_panic{ false };
inline HWND g_game_hwnd{};

inline bool game_focused() {
    DWORD pid = 0;
    HWND h = GetForegroundWindow();
    if (h) GetWindowThreadProcessId(h, &pid);
    return pid && pid == mem::g_pid;
}

void draw_world();
'@
$files['src/cheat.hpp'] = $t

# Runtime offset resolution, safer actor filtering and names.
$t = $files['src/world.hpp']
$t = RR-Edit $t '#include "config.hpp"' "#include `"config.hpp`"`n#include `"reflect.hpp`""
$t = RR-Edit $t 'inline void update_world() {' @'
inline void update_world() {
    static ULONGLONG next_resolve = 0;
    ULONGLONG resolve_now = GetTickCount64();
    if (resolve_now >= next_resolve) {
        reflect::resolve();
        next_resolve = resolve_now + 2000;
    }
'@
$t = RR-Edit $t 'TArray<uintptr_t> actors = mem::read<TArray<uintptr_t>>(level + O.ULevel_Actors);' "if (!level || !O.ULevel_Actors) return;`n    TArray<uintptr_t> actors = mem::read<TArray<uintptr_t>>(level + O.ULevel_Actors);"
$t = RR-Edit $t 'if (!actors.Data || actors.Num > 300000) return;' 'if (!actors.Data || actors.Num <= 0 || actors.Num > 300000) return;'
$t = RR-Edit $t 'if (O.FPostProcess_bOverrideExposureMin) mem::write<uint8_t>(a + O.FPostProcess_bOverrideExposureMin, 1);' 'if (O.APostProcessVolume_Settings && O.FPostProcess_bOverrideExposureMin) mem::write<uint8_t>(a + O.APostProcessVolume_Settings + O.FPostProcess_bOverrideExposureMin, 1);'
$t = RR-Edit $t 'if (O.FPostProcess_bOverrideExposureMax) mem::write<uint8_t>(a + O.FPostProcess_bOverrideExposureMax, 1);' 'if (O.APostProcessVolume_Settings && O.FPostProcess_bOverrideExposureMax) mem::write<uint8_t>(a + O.APostProcessVolume_Settings + O.FPostProcess_bOverrideExposureMax, 1);'
$t = RR-Edit $t 'if (O.FPostProcess_ExposureMin) mem::write<float>(a + O.FPostProcess_ExposureMin, C.brightness);' 'if (O.APostProcessVolume_Settings && O.FPostProcess_ExposureMin) mem::write<float>(a + O.APostProcessVolume_Settings + O.FPostProcess_ExposureMin, C.brightness);'
$t = RR-Edit $t 'if (O.FPostProcess_ExposureMax) mem::write<float>(a + O.FPostProcess_ExposureMax, C.brightness);' 'if (O.APostProcessVolume_Settings && O.FPostProcess_ExposureMax) mem::write<float>(a + O.APostProcessVolume_Settings + O.FPostProcess_ExposureMax, C.brightness);'
$t = RR-Edit $t 'if (!is_class(cls, { "Character", "Pawn" })) continue;' '// PlayerState validation below is the reliable pawn filter.'
$t = RR-Edit $t 'e.name = fname(mem::read<uintptr_t>(O.GNames), at<int32_t>(sb, O.APlayerState_PlayerName));' 'e.name = O.APlayerState_PlayerName ? ue_string(state + O.APlayerState_PlayerName) : std::string{};'
$t = RR-Edit $t 'if (C.esp_skeleton) {' 'if (C.esp_skeleton || (C.aim && C.aim_bone >= 0)) {'
$t = $t.Replace('a + 0x2A0', 'a + O.ACharacter_Mesh')
$files['src/world.hpp'] = $t

# Aim/trigger corrections.
$t = $files['src/aim2.cpp']
$t = RR-Edit $t 'struct Pick { Entity e{}; FVector2 scr{}; float px{ FLT_MAX }; FVector aim{}; };' 'struct Pick { Entity e{}; FVector2 scr{}; float px{ FLT_MAX }; float screen_px{ FLT_MAX }; FVector aim{}; };'
$t = RR-Edit $t 'if (e.is_local) continue;' "if (e.is_local) continue;`n        if (e.team && e.team == C.local_team) continue;"
$t = RR-Edit $t 'if (score < out.px) { out.e = e; out.scr = s; out.px = score; out.aim = aim; }' 'if (score < out.px) { out.e = e; out.scr = s; out.px = score; out.screen_px = px; out.aim = aim; }'
$t = RR-Edit $t 'void run_aim() {' "void run_aim() {`n    if (!game_focused() || g_panic.load()) return;"
$t = RR-Edit $t 'void run_trigger() {' "void run_trigger() {`n    if (!game_focused() || g_panic.load()) return;"
$t = RR-Edit $t 'p.px / (C.aim_fov' 'p.screen_px / (C.aim_fov'
$t = RR-Edit $t 'FVector from = g_local_pos();' "FMinimalViewInfo aim_cam{};`n    if (!read_camera(aim_cam)) return;`n    FVector from = aim_cam.Loc;"
$t = $t.Replace('GetClientRect(GetForegroundWindow(), &r);', 'GetClientRect(g_game_hwnd, &r);')
$files['src/aim2.cpp'] = $t

$t = $files['src/misc2.cpp']
$t = RR-Edit $t 'void run_misc() {' "void run_misc() {`n    if (!game_focused() || g_panic.load()) return;"
$files['src/misc2.cpp'] = $t

# Main-window integration and licensing.
$t = $files['src/main.cpp']
$t = RR-Edit $t '#include "cheat.hpp"' "#include `"cheat.hpp`"`n#include `"reflect.hpp`"`n#include `"license.hpp`"`n#include `"imgui_impl_dx11.h`"`n#include `"imgui_impl_win32.h`""
$t = RR-Edit $t 'std::wstring proc(C.process.begin(), C.process.end());' "if (!rr_license::check()) return 1;`n    std::wstring proc(C.process.begin(), C.process.end());"
$t = RR-Edit $t 'if (!O.GObjects || !O.GNames || !O.GWorld) {' 'if (!O.GNames || !O.GWorld) {'
$t = RR-Edit $t 'WNDCLASSEXW wc{ sizeof(wc) };' "reflect::resolve();`n`n    WNDCLASSEXW wc{ sizeof(wc) };"
$t = RR-Edit $t 'HWND g = game_hwnd();' "HWND g = game_hwnd();`n    g_game_hwnd = g;"
$t = RR-Edit $t 'ShowWindow(hwnd, SW_SHOW);' "ShowWindow(hwnd, SW_SHOW);`n    SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE);"
$t = RR-Edit $t 'if (GetAsyncKeyState(C.hide_key) & 1) hidden = !hidden;' 'if (GetAsyncKeyState(C.hide_key) & 1) { hidden = !hidden; g_panic = hidden; }'
$t = RR-Edit $t 'MSG msg;' "if (WaitForSingleObject(mem::g_h, 0) == WAIT_OBJECT_0) running = false;`n        MSG msg;"
$files['src/main.cpp'] = $t

# Spoofer compilation and valid locally-administered MAC addresses.
$t = $files['spoof/spoof.cpp']
$t = RR-Edit $t '#include <shellapi.h>' "#include <shellapi.h>`n#include <ShlObj.h>"
$t = RR-Edit $t '_wcsicmp(id, p->AdapterName)' '_wcsicmp(id, std::wstring(p->AdapterName, p->AdapterName + lstrlenA(p->AdapterName)).c_str())'
$t = RR-Edit $t 'std::wstring m = rhex(6);' "std::wstring m = rhex(6);`n                m[0] = L'0'; m[1] = L'2';"
$files['spoof/spoof.cpp'] = $t

$t = $files['dump/dump.cpp']
$t = RR-Edit $t 'O.GNames = mem::scan' "O.UObject_NamePrivate = 0x18; O.UObject_ClassPrivate = 0x10;`n    O.GNames = mem::scan"
$files['dump/dump.cpp'] = $t

# UE reflected-property resolver. Unresolved non-reflected features stay off.
$files['src/reflect.hpp'] = @'
#pragma once
#include "config.hpp"
#include <initializer_list>

namespace reflect {

inline bool valid(uintptr_t p) {
    return p > 0x10000 && p < 0x00007FFFFFFFFFFF && !(p & 7);
}

inline uintptr_t super_class(uintptr_t c) {
    static constexpr uintptr_t candidates[]{ 0x40, 0x38, 0x30, 0x48 };
    for (uintptr_t off : candidates) {
        uintptr_t s = mem::read<uintptr_t>(c + off);
        if (valid(s) && obj_class(s).find("Class") != std::string::npos)
            return s;
    }
    return 0;
}

inline uintptr_t property_in_class(uintptr_t c, std::initializer_list<const char*> names) {
    struct Layout { uintptr_t child, next, name, offset; };
    static constexpr Layout layouts[]{
        { 0x50, 0x20, 0x28, 0x4C },
        { 0x48, 0x20, 0x28, 0x4C },
        { 0x58, 0x20, 0x28, 0x4C },
        { 0x48, 0x28, 0x18, 0x44 },
        { 0x38, 0x28, 0x18, 0x44 }
    };
    uintptr_t pool = mem::read<uintptr_t>(O.GNames);
    if (!pool) return 0;

    for (auto l : layouts) {
        uintptr_t f = mem::read<uintptr_t>(c + l.child);
        for (int i = 0; i < 2048 && valid(f); ++i) {
            std::string fn = fname(pool, mem::read<int32_t>(f + l.name));
            if (fn.empty()) break;
            int32_t off = mem::read<int32_t>(f + l.offset);
            for (const char* wanted : names) {
                if (fn == wanted && off >= 0 && off < 0x20000)
                    return (uintptr_t)off;
            }
            f = mem::read<uintptr_t>(f + l.next);
        }
    }
    return 0;
}

inline uintptr_t property(uintptr_t obj, std::initializer_list<const char*> names) {
    if (!valid(obj)) return 0;
    uintptr_t c = mem::read<uintptr_t>(obj + 0x10);
    for (int depth = 0; depth < 32 && valid(c); ++depth) {
        if (uintptr_t off = property_in_class(c, names)) return off;
        c = super_class(c);
    }
    return 0;
}

inline void assign(uintptr_t obj, std::initializer_list<const char*> names, uintptr_t& slot) {
    slot = property(obj, names);
}

inline bool resolve() {
    static bool complete = false;
    if (complete) return true;

    O.UObject_NamePrivate = 0x18;
    O.UObject_ClassPrivate = 0x10;

    O.AActor_RecentlyRendered = 0;
    O.APlayerController_bIsInVehicle = 0;
    O.APlayerController_ControlRotation = 0;
    O.APlayerState_TeamID = 0;
    O.APlayerState_Role = 0;
    O.APlayerState_PlayerName = 0;
    O.ACharacter_bIsAiming = 0;
    O.ACharacter_Mesh = 0;
    O.USkinnedMeshComponent_BoneArray = 0;
    O.USceneComponent_ComponentToWorld = 0;
    O.APlayerCameraManager_DefaultFOV = 0;

    uintptr_t w = world();
    if (!valid(w)) return false;

    assign(w, { "PersistentLevel" }, O.UWorld_PersistentLevel);
    assign(w, { "OwningGameInstance" }, O.UWorld_OwningGameInstance);

    uintptr_t level = O.UWorld_PersistentLevel
        ? mem::read<uintptr_t>(w + O.UWorld_PersistentLevel) : 0;
    if (level) assign(level, { "Actors" }, O.ULevel_Actors);

    uintptr_t gi = O.UWorld_OwningGameInstance
        ? mem::read<uintptr_t>(w + O.UWorld_OwningGameInstance) : 0;
    if (gi) assign(gi, { "LocalPlayers" }, O.UGameInstance_LocalPlayers);

    uintptr_t lp_array = gi && O.UGameInstance_LocalPlayers
        ? mem::read<uintptr_t>(gi + O.UGameInstance_LocalPlayers) : 0;
    uintptr_t lp = lp_array ? mem::read<uintptr_t>(lp_array) : 0;
    if (lp) assign(lp, { "PlayerController" }, O.ULocalPlayer_PlayerController);

    uintptr_t pc = lp && O.ULocalPlayer_PlayerController
        ? mem::read<uintptr_t>(lp + O.ULocalPlayer_PlayerController) : 0;
    if (!pc) return false;

    assign(pc, { "AcknowledgedPawn" }, O.APlayerController_AcknowledgedPawn);
    assign(pc, { "PlayerCameraManager" }, O.APlayerController_CameraManager);
    assign(pc, { "RootComponent" }, O.AActor_RootComponent);
    assign(pc, { "Owner" }, O.AActor_Owner);

    uintptr_t cm = O.APlayerController_CameraManager
        ? mem::read<uintptr_t>(pc + O.APlayerController_CameraManager) : 0;
    if (cm) {
        uintptr_t cache = property(cm, { "CameraCachePrivate", "CameraCache" });
        if (cache) O.APlayerCameraManager_Cache = cache + 0x10;
        uintptr_t fov = property(cm, { "DefaultFOV" });
        if (fov) O.APlayerCameraManager_DefaultFOV = fov;
    }

    uintptr_t pawn = O.APlayerController_AcknowledgedPawn
        ? mem::read<uintptr_t>(pc + O.APlayerController_AcknowledgedPawn) : 0;
    if (!pawn) return false;

    assign(pawn, { "RootComponent" }, O.AActor_RootComponent);
    assign(pawn, { "PlayerState" }, O.APawn_PlayerState);
    assign(pawn, { "Controller" }, O.APawn_Controller);
    assign(pawn, { "Mesh" }, O.ACharacter_Mesh);
    assign(pawn, { "Health", "CurrentHealth" }, O.ACharacter_Health);
    assign(pawn, { "MaxHealth", "MaximumHealth" }, O.ACharacter_MaxHealth);
    assign(pawn, { "HeldWeapon", "CurrentWeapon", "EquippedWeapon" }, O.APawn_HeldWeapon);

    uintptr_t root = O.AActor_RootComponent
        ? mem::read<uintptr_t>(pawn + O.AActor_RootComponent) : 0;
    if (root) {
        assign(root, { "RelativeLocation" }, O.USceneComponent_Location);
        assign(root, { "ComponentVelocity", "Velocity" }, O.USceneComponent_Velocity);
    }

    uintptr_t state = O.APawn_PlayerState
        ? mem::read<uintptr_t>(pawn + O.APawn_PlayerState) : 0;
    if (state)
        assign(state, { "PlayerName", "PlayerNamePrivate" }, O.APlayerState_PlayerName);

    uintptr_t weapon = O.APawn_HeldWeapon
        ? mem::read<uintptr_t>(pawn + O.APawn_HeldWeapon) : 0;
    if (weapon) {
        assign(weapon, { "Ammo", "CurrentAmmo", "ClipAmmo" }, O.AWeapon_Ammo);
        assign(weapon, { "Recoil", "CurrentRecoil" }, O.AWeapon_Recoil);
        assign(weapon, { "Spread", "CurrentSpread" }, O.AWeapon_Spread);
    }

    complete = O.AActor_RootComponent && O.APawn_PlayerState && O.USceneComponent_Location;
    return complete;
}
}
'@

# Offline 24-hour trial; private owner file grants lifetime.
$files['src/license.hpp'] = @'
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
'@


# ---------------------------------------------------------------- write
$written = 0
foreach ($k in $files.Keys) {
    $p = Join-Path $root $k
    $d = Split-Path -Parent $p
    if ($d -and -not (Test-Path $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
    [IO.File]::WriteAllText($p, $files[$k], (New-Object Text.UTF8Encoding $false))
    Write-Host ("  " + $k)
    $written++
}
Write-Host ""
Write-Host ("wrote " + $written + " files to " + $root)
Write-Host ""
Write-Host "next: build.bat"