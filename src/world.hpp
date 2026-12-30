#pragma once
#include "config.hpp"
#include "reflect.hpp"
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
    static ULONGLONG next_resolve = 0;
    ULONGLONG resolve_now = GetTickCount64();
    if (resolve_now >= next_resolve) {
        reflect::resolve();
        next_resolve = resolve_now + 2000;
    }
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
    if (!level || !O.ULevel_Actors) return;
    TArray<uintptr_t> actors = mem::read<TArray<uintptr_t>>(level + O.ULevel_Actors);
    if (!actors.Data || actors.Num <= 0 || actors.Num > 300000) return;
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
                if (O.APostProcessVolume_Settings && O.FPostProcess_bOverrideExposureMin) mem::write<uint8_t>(a + O.APostProcessVolume_Settings + O.FPostProcess_bOverrideExposureMin, 1);
                if (O.APostProcessVolume_Settings && O.FPostProcess_bOverrideExposureMax) mem::write<uint8_t>(a + O.APostProcessVolume_Settings + O.FPostProcess_bOverrideExposureMax, 1);
                if (O.APostProcessVolume_Settings && O.FPostProcess_ExposureMin) mem::write<float>(a + O.APostProcessVolume_Settings + O.FPostProcess_ExposureMin, C.brightness);
                if (O.APostProcessVolume_Settings && O.FPostProcess_ExposureMax) mem::write<float>(a + O.APostProcessVolume_Settings + O.FPostProcess_ExposureMax, C.brightness);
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
            l.distance = len(sub(l.pos, cam.Loc)) / unity::SCALE;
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
            c.distance = len(sub(c.pos, cam.Loc)) / unity::SCALE;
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
            v.distance = len(sub(v.pos, cam.Loc)) / unity::SCALE;
            v.speed = len(mem::read<FVector>(root + O.USceneComponent_Velocity)) / unity::SCALE;
            veh.push_back(v);
            continue;
        }
        if (is_class(cls, { "Homestead", "Plot" })) {
            Block b; if (!grab(a, b)) continue;
            uintptr_t root = at<uintptr_t>(b, O.AActor_RootComponent);
            if (!root) continue;
            Base bb{}; bb.actor = a;
            bb.pos = mem::read<FVector>(root + O.USceneComponent_Location);
            bb.distance = len(sub(bb.pos, cam.Loc)) / unity::SCALE;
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
        // PlayerState validation below is the reliable pawn filter.

        Block b; if (!grab(a, b)) continue;
        uintptr_t state = at<uintptr_t>(b, O.APawn_PlayerState);
        if (!state) continue;
        uintptr_t root = at<uintptr_t>(b, O.AActor_RootComponent);
        if (!root) continue;

        Entity e{};
        e.actor = a; e.cls = cls;
        e.pos = unity::world_pos(e.actor);
        e.vel = mem::read<FVector>(root + O.USceneComponent_Velocity);
        e.head = { e.pos.X, e.pos.Y, e.pos.Z + 1.7f };
        e.distance = len(sub(e.pos, cam.Loc)) / unity::SCALE;
        e.is_local = (a == me);
        e.visible = O.AActor_RecentlyRendered ? (at<uint8_t>(b, O.AActor_RecentlyRendered) & 1) != 0 : true;
        e.health = O.ACharacter_Health ? at<float>(b, O.ACharacter_Health) : 100.f;
        e.max_health = O.ACharacter_MaxHealth ? at<float>(b, O.ACharacter_MaxHealth) : 100.f;
        e.aiming_at_me = O.ACharacter_bIsAiming ? (at<uint8_t>(b, O.ACharacter_bIsAiming) & 1) != 0 : false;

        uintptr_t epc = O.APawn_Controller ? at<uintptr_t>(b, O.APawn_Controller) : 0;
        if (epc && O.APlayerController_bIsInVehicle)
            e.in_vehicle = mem::read<uint8_t>(epc + O.APlayerController_bIsInVehicle) != 0;

        Block sb; if (grab(state, sb)) {
            e.name = O.APlayerState_PlayerName ? ue_string(state + O.APlayerState_PlayerName) : std::string{};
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

        if (C.esp_skeleton || (C.aim && C.aim_bone >= 0)) {
            e.mesh = mem::read<uintptr_t>(a + O.ACharacter_Mesh);
            if (e.mesh) build_skeleton(e.mesh, C.bones, e.skel);
        }
        if (C.chams && O.UPrimitiveComponent_bRenderCustomDepth) {
            uintptr_t mesh = mem::read<uintptr_t>(a + O.ACharacter_Mesh);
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