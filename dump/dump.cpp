#include "sdk.hpp"
#include <cstdio>
#include <cstring>

static constexpr uintptr_t FField_Name = 0x20;
static constexpr uintptr_t FProperty_Offset = 0x4C;
static constexpr uintptr_t UStruct_Child = 0x48;
static constexpr uintptr_t FField_Next = 0x18;

int main(int argc, char** argv) {
    if (!mem::attach(L"ROB RUN.exe")) { puts("game not running"); return 1; }

    O.UObject_NamePrivate = 0x18; O.UObject_ClassPrivate = 0x10;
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