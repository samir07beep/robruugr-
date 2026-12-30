cmake_minimum_required(VERSION 3.20)
project(robrun CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release)
endif()

add_compile_options(/utf-8 /W3 /wd4267 /wd4244)
add_compile_definitions(_CRT_SECURE_NO_WARNINGS NOMINMAX WIN32_LEAN_AND_MEAN)

include(FetchContent)
FetchContent_Declare(imgui
    GIT_REPOSITORY https://github.com/ocornut/imgui
    GIT_TAG docking
    GIT_SHALLOW TRUE)
FetchContent_Declare(json
    GIT_REPOSITORY https://github.com/nlohmann/json
    GIT_TAG v3.11.3
    GIT_SHALLOW TRUE)
FetchContent_MakeAvailable(imgui json)

add_library(imgui_lib STATIC
    ${imgui_SOURCE_DIR}/imgui.cpp
    ${imgui_SOURCE_DIR}/imgui_draw.cpp
    ${imgui_SOURCE_DIR}/imgui_tables.cpp
    ${imgui_SOURCE_DIR}/imgui_widgets.cpp
    ${imgui_SOURCE_DIR}/backends/imgui_impl_dx11.cpp
    ${imgui_SOURCE_DIR}/backends/imgui_impl_win32.cpp)
target_include_directories(imgui_lib PUBLIC ${imgui_SOURCE_DIR} ${imgui_SOURCE_DIR}/backends)
# Obsolete ImGui overloads enabled for cross-version compatibility

add_executable(robrun
    src/main.cpp src/cheat.cpp src/esp2.cpp src/aim2.cpp src/misc2.cpp)
target_include_directories(robrun PRIVATE src)
target_link_libraries(robrun PRIVATE imgui_lib nlohmann_json::nlohmann_json d3d11 dxgi dwmapi shell32)
target_link_options(robrun PRIVATE /SUBSYSTEM:WINDOWS /ENTRY:wWinMainCRTStartup)

add_executable(dump dump/dump.cpp)
target_include_directories(dump PRIVATE src)

add_executable(spoof spoof/spoof.cpp)
target_link_libraries(spoof PRIVATE iphlpapi shell32)