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