#pragma once
#include "mem.hpp"
#include <cmath>
#include <string>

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

inline uintptr_t world() { return mem::read<uintptr_t>(O.GWorld); }

inline uintptr_t local_pc() {
    uintptr_t gi = mem::read<uintptr_t>(world() + O.UWorld_OwningGameInstance);
    uintptr_t lp = mem::read<uintptr_t>(mem::read<uintptr_t>(gi + O.UGameInstance_LocalPlayers));
    return mem::read<uintptr_t>(lp + O.ULocalPlayer_PlayerController);
}

inline uintptr_t local_pawn() {
    uintptr_t pc = local_pc();
    return pc && O.APlayerController_AcknowledgedPawn ? mem::read<uintptr_t>(pc + O.APlayerController_AcknowledgedPawn) : 0;
}

inline bool read_camera(FMinimalViewInfo& out) {
    uintptr_t pc = local_pc();
    if (!pc) return false;
    uintptr_t cm = mem::read<uintptr_t>(pc + O.APlayerController_CameraManager);
    if (!cm || !O.APlayerController_CameraManager || !O.APlayerCameraManager_Cache) return false;
    out = mem::read<FMinimalViewInfo>(cm + O.APlayerCameraManager_Cache);
    return out.FOV > 1.f && out.FOV < 179.f;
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