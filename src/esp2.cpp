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
    RECT r; GetClientRect(g_game_hwnd, &r);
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
        if (C.esp_distance_text) { snprintf(buf, sizeof buf, "%.0fm", e.distance); d->AddText({ feet.X - w / 2, feet.Y + 2 }, col, buf); }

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