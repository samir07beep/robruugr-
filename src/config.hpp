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
          esp_weapon{}, esp_health{}, esp_distance_text{}, esp_snapline{}, esp_aimline{},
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
    esp, esp_self, esp_box,
    esp_head_dot, esp_skeleton, esp_name, esp_weapon, esp_health, esp_distance_text,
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