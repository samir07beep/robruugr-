#include "cheat.hpp"
#include "reflect.hpp"
#include "license.hpp"
#include "imgui_impl_dx11.h"
#include "imgui_impl_win32.h"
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
            ImGui::SameLine(); ImGui::Checkbox("Distance", &C.esp_distance_text);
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

    if (!rr_license::check()) return 1;
    std::wstring proc(C.process.begin(), C.process.end());
    if (!mem::attach(proc.c_str())) {
        MessageBoxW(0, L"Game not running. Start ROB RUN and load into a server first.",
                    L"robrun", MB_ICONERROR);
        return 1;
    }
    if (!O.GObjects) O.GObjects = mem::scan("48 8B 05 ?? ?? ?? ?? 48 8B 0C C8");
    if (!O.GNames) O.GNames = mem::scan("48 8B 0D ?? ?? ?? ?? 48 85 C9 74");
    if (!O.GWorld) O.GWorld = mem::scan("48 8B 05 ?? ?? ?? ?? 48 8B 88");
    if (!O.GNames || !O.GWorld) {
        MessageBoxW(0, L"Signatures failed. Run dump.exe to resolve offsets.",
                    L"robrun", MB_ICONERROR);
        return 1;
    }

    reflect::resolve();

    WNDCLASSEXW wc{ sizeof(wc) };
    wc.lpfnWndProc = wndproc;
    wc.hInstance = GetModuleHandleW(0);
    wc.lpszClassName = L"rbov";
    wc.hCursor = LoadCursor(0, IDC_ARROW);
    RegisterClassExW(&wc);

    HWND g = game_hwnd();
    g_game_hwnd = g;
    RECT gr; GetClientRect(g, &gr);
    POINT tl{ 0, 0 }; ClientToScreen(g, &tl);
    hwnd = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TRANSPARENT | WS_EX_LAYERED,
        L"rbov", L"robrun", WS_POPUP, tl.x, tl.y, gr.right, gr.bottom, 0, 0, wc.hInstance, 0);
    SetLayeredWindowAttributes(hwnd, 0, 255, LWA_ALPHA);
    ShowWindow(hwnd, SW_SHOW);
    SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE);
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
        if (WaitForSingleObject(mem::g_h, 0) == WAIT_OBJECT_0) running = false;
        MSG msg;
        while (PeekMessageW(&msg, 0, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        if (GetAsyncKeyState(C.menu_key) & 1) open = !open;
        if (GetAsyncKeyState(C.hide_key) & 1) { hidden = !hidden; g_panic = hidden; }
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