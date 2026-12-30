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

struct Pick { Entity e{}; FVector2 scr{}; float px{ FLT_MAX }; float screen_px{ FLT_MAX }; FVector aim{}; };

static bool pick_target(Pick& out) {
    FMinimalViewInfo cam{};
    if (!read_camera(cam)) return false;
    RECT r; GetClientRect(g_game_hwnd, &r);
    float sw = (float)r.right, sh = (float)r.bottom;

    std::lock_guard lk(g_mtx);
    for (auto& e : g_entities) {
        if (e.is_local) continue;
        if (e.team && e.team == C.local_team) continue;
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
        if (score < out.px) { out.e = e; out.scr = s; out.px = score; out.screen_px = px; out.aim = aim; }
    }
    return out.px < FLT_MAX;
}

void run_aim() {
    if (!game_focused() || g_panic.load()) return;
    bool held = (GetAsyncKeyState(C.aim_key) & 0x8000) != 0;
    if (!C.aim || !held) return;
    Pick p;
    if (!pick_target(p)) return;
    if (!roll(C.aim_hitchance)) return;

    if (C.aim_mode == 0) {
        RECT r; GetClientRect(g_game_hwnd, &r);
        float sw = (float)r.right, sh = (float)r.bottom;
        float dx = (p.scr.X - sw / 2) / C.aim_smooth;
        float dy = (p.scr.Y - sh / 2) / C.aim_smooth;
        if (fabsf(dx) + fabsf(dy) < 1.f) return;
        if (C.aim_humanize && rnd(0, 1) < C.aim_pause_chance) return;
        float j = 1.f + rnd(-C.aim_jitter, C.aim_jitter);
        if (C.aim_ease) j *= 0.35f + 0.65f * std::clamp(p.screen_px / (C.aim_fov + 1.f), 0.f, 1.f);
        send_rel(dx * j / C.sensitivity, dy * j / C.sensitivity);
        return;
    }

    uintptr_t pc = local_pc();
    if (!pc) return;
    FMinimalViewInfo aim_cam{};
    if (!read_camera(aim_cam)) return;
    FVector from = aim_cam.Loc;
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
    if (!game_focused() || g_panic.load()) return;
    if (!C.trigger || !(GetAsyncKeyState(C.trigger_key) & 0x8000)) return;
    Pick p;
    if (!pick_target(p)) return;
    RECT r; GetClientRect(g_game_hwnd, &r);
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