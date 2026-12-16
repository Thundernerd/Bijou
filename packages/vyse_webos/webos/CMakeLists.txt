cmake_minimum_required(VERSION 3.14)
set(PROJECT_NAME "vyse_webos")
project(${PROJECT_NAME} LANGUAGES C CXX)

find_package(PkgConfig)
pkg_check_modules(GLIB REQUIRED glib-2.0)
pkg_check_modules(NDLMEDIA REQUIRED ndlmedia)

# 32-bit TVs pass floats in integer registers (as LG's own plugins do).
if( ${CMAKE_SYSTEM_PROCESSOR} STREQUAL "arm" AND
    NOT "${CMAKE_CXX_COMPILER}" MATCHES "aarch64" )
  add_compile_options(-mfpu=neon -mfloat-abi=softfp)
endif()

# LG's tool links "<package>_plugin" into the runner; the name must stay.
set(PLUGIN_NAME "vyse_webos_plugin")

add_library(${PLUGIN_NAME} SHARED
  "vyse_webos_plugin.cc"
)

apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)

target_include_directories(${PLUGIN_NAME} INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_include_directories(${PLUGIN_NAME} PRIVATE
  ${CMAKE_CURRENT_SOURCE_DIR}
  ${GLIB_INCLUDE_DIRS}
  ${NDLMEDIA_INCLUDE_DIRS}
)

target_link_libraries(${PLUGIN_NAME} PRIVATE
  flutter
  ${GLIB_LIBRARIES}
  ${NDLMEDIA_LIBRARIES}
  atomic
  dl
)

# Needed on webOS 4 (no exported windows); LG's webOS 26 header may no longer declare it.
include(CheckCXXSymbolExists)
set(CMAKE_REQUIRED_INCLUDES ${NDLMEDIA_INCLUDE_DIRS})
set(CMAKE_REQUIRED_LIBRARIES ${NDLMEDIA_LIBRARIES})
check_cxx_symbol_exists(NDL_MediaSetDisplayWindow "NDL/NDL_media.h" VYSE_HAVE_NDL_SET_DISPLAY_WINDOW)
unset(CMAKE_REQUIRED_INCLUDES)
unset(CMAKE_REQUIRED_LIBRARIES)
if(VYSE_HAVE_NDL_SET_DISPLAY_WINDOW)
  target_compile_definitions(${PLUGIN_NAME} PRIVATE VYSE_HAVE_NDL_SET_DISPLAY_WINDOW)
endif()

# flutter_js ships libquickjs_c_bridge_plugin.so for x86-64 only, so build it for the TV from
# the upstream source; its exports must match what flutter_js 0.8.7 looks up by name.
include(FetchContent)
FetchContent_Declare(quickjs_c_bridge
  GIT_REPOSITORY https://github.com/abner/quickjs-c-bridge.git
  GIT_TAG 7204d9bf1afbe0550d51d7decdcce398b2c22e1a
)
FetchContent_MakeAvailable(quickjs_c_bridge)
set(QJS_DIR "${quickjs_c_bridge_SOURCE_DIR}/cxx")
file(STRINGS "${QJS_DIR}/quickjs/VERSION" QJS_VERSION)

add_library(quickjs_c_bridge_plugin SHARED
  "${QJS_DIR}/quickjs/cutils.c"
  "${QJS_DIR}/quickjs/libregexp.c"
  "${QJS_DIR}/quickjs/libunicode.c"
  "${QJS_DIR}/quickjs/quickjs.c"
  "${QJS_DIR}/libfastdev_quickjs_runtime.cpp"
  "quickjs_memory_limit.cc"
)
# This QuickJS returns a pointer where an int is declared; newer compilers reject it otherwise.
target_compile_options(quickjs_c_bridge_plugin PRIVATE -O2 -w
  $<$<COMPILE_LANGUAGE:C>:-Wno-int-conversion>)
target_compile_definitions(quickjs_c_bridge_plugin PRIVATE
  _GNU_SOURCE
  "CONFIG_VERSION=\"${QJS_VERSION}\""
)
target_compile_features(quickjs_c_bridge_plugin PUBLIC cxx_std_17)
target_include_directories(quickjs_c_bridge_plugin PRIVATE "${QJS_DIR}")
set_target_properties(quickjs_c_bridge_plugin PROPERTIES
  POSITION_INDEPENDENT_CODE ON
  C_VISIBILITY_PRESET hidden
  CXX_VISIBILITY_PRESET hidden)
find_package(Threads REQUIRED)
target_link_libraries(quickjs_c_bridge_plugin PRIVATE m Threads::Threads atomic)

# Stand-ins that supply what older webOS TVs lack (see webos/README.md); unused on webOS 26.
add_library(vyse_fallback SHARED "older/vyse_fallback.c")
# Uses symbols from the TV's Wayland library, which is always loaded first.
target_link_options(vyse_fallback PRIVATE "-Wl,--unresolved-symbols=ignore-all")

add_library(vyse_wayland SHARED "older/vyse_wayland.c")
target_link_libraries(vyse_wayland PRIVATE dl Threads::Threads)

add_library(vyse_sdevent SHARED "older/vyse_sdevent.c")
# This link puts vyse_fallback last in symbol lookup; vyse_sdevent must use a symbol from it or
# LG's build drops it as unused.
target_link_libraries(vyse_sdevent PRIVATE vyse_fallback dl)
# Symbol versions must match the libsystemd ones the embedder asks for.
target_link_options(vyse_sdevent PRIVATE "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/older/vyse_sdevent.map")
set_target_properties(vyse_sdevent PROPERTIES LINK_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/older/vyse_sdevent.map")

add_library(vyse_wlegl SHARED "older/vyse_wlegl.c")
target_link_libraries(vyse_wlegl PRIVATE dl)

add_library(vyse_start SHARED "older/vyse_start.c")
target_link_libraries(vyse_start PRIVATE dl)

# Takes SDL's soname so the media library's dlopen of SDL finds it instead of the TV's own.
add_library(vyse_sdl SHARED "older/vyse_sdl.c")
set_target_properties(vyse_sdl PROPERTIES NO_SONAME ON)
target_link_options(vyse_sdl PRIVATE "-Wl,-soname,libSDL2-2.0.so.0")

foreach(standin vyse_fallback vyse_wayland vyse_sdevent vyse_wlegl vyse_start vyse_sdl)
  target_compile_options(${standin} PRIVATE -O2 -Wall -Werror)
  set_target_properties(${standin} PROPERTIES
    POSITION_INDEPENDENT_CODE ON
    C_VISIBILITY_PRESET hidden)
endforeach()

# Test harness for vyse_wayland, run by tool/webos/older.sh; not packaged.
foreach(shape old new)
  add_library(vyse_fake_wayland_${shape} SHARED "older/test/fake_wayland.c")
  target_compile_options(vyse_fake_wayland_${shape} PRIVATE -O1 -Wall -Werror)
  set_target_properties(vyse_fake_wayland_${shape} PROPERTIES
    OUTPUT_NAME vyse_fake_wayland
    LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/wayland_test/fake-${shape}"
    POSITION_INDEPENDENT_CODE ON)
endforeach()
target_compile_definitions(vyse_fake_wayland_new PRIVATE VYSE_FAKE_NEW)
add_executable(vyse_wayland_test "older/test/wayland_test.c")
target_compile_options(vyse_wayland_test PRIVATE -O1 -Wall -Werror)
# vyse_wayland must link first so its interposed functions win, as in the package.
target_link_libraries(vyse_wayland_test PRIVATE vyse_wayland vyse_fake_wayland_old)
set_target_properties(vyse_wayland_test PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/wayland_test"
  SKIP_BUILD_RPATH TRUE)

set(VYSE_BUNDLED
  "$<TARGET_FILE:quickjs_c_bridge_plugin>"
  "$<TARGET_FILE:vyse_fallback>"
  "$<TARGET_FILE:vyse_wayland>"
  "$<TARGET_FILE:vyse_sdevent>"
  "$<TARGET_FILE:vyse_wlegl>"
  "$<TARGET_FILE:vyse_start>"
  "$<TARGET_FILE:vyse_sdl>"
)
set(vyse_webos_bundled_libraries ${VYSE_BUNDLED} PARENT_SCOPE)
