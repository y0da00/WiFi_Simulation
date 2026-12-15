cmake_minimum_required(VERSION 3.17)
project(evac_native LANGUAGES CXX)

set(GODOTCPP_TARGET "template_release" CACHE STRING "")
set(GODOTCPP_CUSTOM_API_FILE "${CMAKE_CURRENT_SOURCE_DIR}/extension_api.json" CACHE FILEPATH "")
set(CMAKE_BUILD_TYPE "Release" CACHE STRING "")

add_subdirectory(godot-cpp)

add_library(evac_native SHARED src/evac_policy_native.cpp src/evac_policy_native.h src/register_types.cpp)
target_link_libraries(evac_native PRIVATE godot-cpp)
target_compile_options(evac_native PRIVATE -O3)
set_target_properties(
    evac_native
    PROPERTIES
        CXX_STANDARD 17
        CXX_EXTENSIONS OFF
        CXX_VISIBILITY_PRESET hidden
        POSITION_INDEPENDENT_CODE ON
        PREFIX "lib"
        OUTPUT_NAME "evac_native.linux.x86_64"
        LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/bin"
)
