#include "cheat.hpp"

static FVector  fc_pos{};
static FRotator fc_rot{};
static bool     fc_on{};
static FMinimalViewInfo fc_base{};
static POINT    fc_last{};

void run_misc() {
    if (!game_focused() || g_panic.load()) return;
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