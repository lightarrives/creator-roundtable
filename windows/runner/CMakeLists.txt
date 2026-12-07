cmake_minimum_required(VERSION 3.20)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "desktop_network_bridge.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Older Flutter SDKs use Skia by default and have no Impeller switch API.
# Recheck the actual headers when configuring, including after SDK changes.
include(CheckCXXSourceCompiles)
include(CMakePushCheckState)
cmake_push_check_state(RESET)
set(CMAKE_REQUIRED_INCLUDES
  "${FLUTTER_MANAGED_DIR}/ephemeral/cpp_client_wrapper/include"
  "${FLUTTER_MANAGED_DIR}/ephemeral")
unset(ZHIBAN_FLUTTER_HAS_IMPELLER_SWITCH CACHE)
check_cxx_source_compiles("
  #include <flutter/dart_project.h>
  void configure(flutter::DartProject& project) {
    project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
  }
  int main() { return 0; }
" ZHIBAN_FLUTTER_HAS_IMPELLER_SWITCH)
cmake_pop_check_state()
if(ZHIBAN_FLUTTER_HAS_IMPELLER_SWITCH)
  target_compile_definitions(${BINARY_NAME} PRIVATE ZHIBAN_FLUTTER_HAS_IMPELLER_SWITCH)
endif()

# Force MSVC to read source files as UTF-8 so non-ASCII content (e.g. the window
# title L"博主圆桌" in main.cpp) parses correctly and never trips C4819, which the
# standard /WX setting would escalate to a build error on GBK (code page 936).
if(MSVC)
  target_compile_options(${BINARY_NAME} PRIVATE "/utf-8")
endif()

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "iphlpapi.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
