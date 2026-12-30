cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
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
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)

# Use the installed Evergreen runtime. Only the pinned WebView2 loader is linked.
set(WV_DIR "${CMAKE_CURRENT_BINARY_DIR}/webview2")
set(WV_SDK "${WV_DIR}/build/native")
if(NOT EXISTS "${WV_SDK}/include/WebView2.h")
  file(MAKE_DIRECTORY "${WV_DIR}")
  file(DOWNLOAD
    "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.2903.40/microsoft.web.webview2.1.0.2903.40.nupkg"
    "${WV_DIR}/sdk.zip"
    EXPECTED_HASH SHA256=ef128016dd1e51c59178c827ed5b8aa3322c57afa8675d930f8109505542ad74
    TLS_VERIFY ON)
  execute_process(COMMAND "${CMAKE_COMMAND}" -E tar xf sdk.zip
    WORKING_DIRECTORY "${WV_DIR}" RESULT_VARIABLE unpack)
  if(NOT unpack EQUAL 0)
    message(FATAL_ERROR "Failed to extract WebView2 SDK")
  endif()
endif()
if(CMAKE_GENERATOR_PLATFORM MATCHES "[Aa][Rr][Mm]64")
  set(WV_ARCH arm64)
else()
  set(WV_ARCH x64)
endif()
target_sources(${BINARY_NAME} PRIVATE login.cpp)
target_include_directories(${BINARY_NAME} SYSTEM PRIVATE "${WV_SDK}/include")
target_link_libraries(${BINARY_NAME} PRIVATE "${WV_SDK}/${WV_ARCH}/WebView2LoaderStatic.lib" shlwapi ole32 version user32)
target_sources(${BINARY_NAME} PRIVATE ssh_keys.cpp)
target_link_libraries(${BINARY_NAME} PRIVATE crypt32)
