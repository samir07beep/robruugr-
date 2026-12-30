#pragma once
#include "config.hpp"
#include "world.hpp"
#include "imgui.h"
#include <algorithm>
#include <atomic>
#include <cmath>

inline FVector g_local_pos() {
    if (!g_local_pawn || !O.AActor_RootComponent) return {};
    uintptr_t root = mem::read<uintptr_t>(g_local_pawn + O.AActor_RootComponent);
    return root ? mem::read<FVector>(root + O.USceneComponent_Location) : FVector{};
}

inline std::atomic<bool> g_panic{ false };
inline HWND g_game_hwnd{};

inline bool game_focused() {
    DWORD pid = 0;
    HWND h = GetForegroundWindow();
    if (h) GetWindowThreadProcessId(h, &pid);
    return pid && pid == mem::g_pid;
}

void draw_world();
void run_aim();
void run_trigger();
void run_misc();