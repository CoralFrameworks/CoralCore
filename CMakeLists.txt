# ==================================================================================================
# CoralCore
# ==================================================================================================
# The foundation framework: utils, core, event and observer. Minilog is a separate repository and is
# carried as a submodule under libs/minilog for a standalone checkout; the tests use
# GoogleTest from the third_party/libgtest submodule. Minilog comes with the recursive update; libgtest
# carries `update = none` so that a parent project's recursive update does not download a gtest copy
# that this file would only ever skip, so a standalone checkout asks for it explicitly:
#
#   git submodule update --init --recursive
#   git -c submodule.third_party/libgtest.update=checkout submodule update --init third_party/libgtest
#
# A standalone checkout builds the tests and the demos:
#
#   cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
#   cmake --build build
#   ctest --test-dir build --output-on-failure
#
# The libraries and the demos do not need GoogleTest, so a checkout without the submodules can still
# be verified with the tests off:
#
#   cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCORAL_BUILD_TESTS=OFF
#   cmake --build build
#   ./build/demo/coralcore_demo_hello

cmake_minimum_required(VERSION 3.19)

# A standalone iOS build has to name a deployment target. If it does not, CMake
# and the compiler fall back to the SDK version, which silently produces
# binaries that only run on the newest iOS. Pick the oldest release that the
# libc++ std::format implementation used by Minilog supports; an application
# tree is left alone so its own deployment target wins.
if (CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR AND
    CMAKE_SYSTEM_NAME STREQUAL "iOS" AND NOT CMAKE_OSX_DEPLOYMENT_TARGET)
  set(CMAKE_OSX_DEPLOYMENT_TARGET "16.3" CACHE STRING "Minimum iOS deployment target" FORCE)
endif ()

project(CoralCore LANGUAGES CXX)

# Minilog formats messages with std::format. libc++ marks the floating-point
# std::to_chars overloads that std::format uses as available only from iOS 16.3 /
# macOS 13.3, so an Apple build that explicitly asks for an older deployment
# target will fail inside <format>. Point at the cause instead of the symptom.
if (APPLE AND CMAKE_OSX_DEPLOYMENT_TARGET)
  if (IOS AND CMAKE_OSX_DEPLOYMENT_TARGET VERSION_LESS 16.3)
    message(WARNING
        "CoralCore requires an iOS deployment target of 16.3 or newer: Minilog uses std::format, "
        "whose libc++ implementation needs iOS 16.3.")
  elseif (NOT IOS AND CMAKE_OSX_DEPLOYMENT_TARGET VERSION_LESS 13.3)
    message(WARNING
        "CoralCore requires a macOS deployment target of 13.3 or newer: Minilog uses std::format, "
        "whose libc++ implementation needs macOS 13.3.")
  endif ()
endif ()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

include(cmake/CoralBuild.cmake)

# ==================================================================================================
# Library type
#
# `CORAL_BUILD_LIBRARY_SHARED=ON` builds the four libraries as shared objects named `coral-<name>`
# (`libcoral-core.so`, `coral-core.dll`, `libcoral-core.dylib`), so several programs can share one
# copy instead of each linking its own static one. It is a top-level decision: a project that embeds
# CoralCore sets the option and gets one set of shared libraries for all of its targets.
# ==================================================================================================
option(CORAL_BUILD_LIBRARY_SHARED
    "Build the CoralCore libraries as shared libraries (libcoral-<name>.so / coral-<name>.dll)" OFF)

if (CORAL_BUILD_LIBRARY_SHARED AND MSVC)
  # A shared library needs *one* heap. With the static CRT every module -- the executable and each
  # DLL -- gets its own, so a `std::string` built in a library and destroyed in the program frees
  # memory on the wrong heap and the debug heap stops with
  # `__acrt_first_block == header`. The shared build therefore overrides USE_STATIC_CRT, before the
  # global settings are applied.
  set(USE_STATIC_CRT OFF CACHE BOOL "Link against the static runtime libraries." FORCE)
  message(STATUS "CoralCore: shared build; using the dynamic CRT (USE_STATIC_CRT forced OFF)")
endif ()

coral_core_global_build_settings()

# One public include root for the whole framework: core, event, observer, utils and jni all live
# under include/.
set(CORAL_CORE_INCLUDE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/include")

# The Minilog CMakeLists uses the same top-level pattern: a standalone checkout gets its own defaults,
# while a parent project's settings win.
if (CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
  set(CORAL_CORE_TOP_LEVEL ON)
else ()
  set(CORAL_CORE_TOP_LEVEL OFF)
endif ()

# Tests default to on for a standalone checkout, and off when CoralCore is added to an application
# tree, where the application's CORAL_BUILD_TESTS decides. CORAL_BUILD_TESTS is the public switch: a
# caller that passes -DCORAL_BUILD_TESTS=OFF gets no tests, including when CoralCore is top-level.
if (CORAL_CORE_TOP_LEVEL)
  if (NOT DEFINED IS_HOST_PLATFORM)
    set(IS_HOST_PLATFORM TRUE)
  endif ()
  set(_coralcore_tests_default ON)
else ()
  set(_coralcore_tests_default OFF)
endif ()
option(CORAL_BUILD_TESTS "Build the CoralCore tests" ${_coralcore_tests_default})
set(CORAL_CORE_BUILD_TESTS ${CORAL_BUILD_TESTS} CACHE BOOL "Build the CoralCore tests" FORCE)

if (CORAL_BUILD_TESTS)
  enable_testing()
endif ()

# The demos in demo/ are usage examples and a standalone smoke test: each one exercises a module and
# checks its result. They are built for a standalone checkout only; an application tree does not need
# example executables, but can ask for them with -DCORAL_CORE_BUILD_DEMOS=ON.
set(CORAL_CORE_LIBRARY_TYPE STATIC)
if (CORAL_BUILD_LIBRARY_SHARED)
  set(CORAL_CORE_LIBRARY_TYPE SHARED)
  # Everything that ends up inside a shared object has to be position independent, including the
  # static Minilog that `core` and `event` link into it.
  set(CMAKE_POSITION_INDEPENDENT_CODE ON)
  # Libraries and the executables that link them share one `bin`, so a Windows test run finds its
  # DLLs without a PATH entry and the install tree is the same on every platform.
  set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
  set(CMAKE_LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/lib")
  set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/lib")
endif ()

# Installs a library target. A shared build names the file `coral-<target>` (and versions it when the
# surrounding project carries a version) so the installed file says which framework it belongs to; a
# static build keeps the plain target name.
function(coral_core_install target)
  if (CORAL_BUILD_LIBRARY_SHARED)
    set_target_properties(${target} PROPERTIES OUTPUT_NAME "${target}")
    if (DEFINED CORAL_VERSION AND NOT CORAL_VERSION STREQUAL "")
      string(REGEX MATCH "^[0-9]+" major "${CORAL_VERSION}")
      if (NOT major STREQUAL "")
        set_target_properties(${target} PROPERTIES VERSION "${CORAL_VERSION}" SOVERSION "${major}")
      endif ()
    endif ()
  endif ()
  install(TARGETS ${target} ${ARGN}
      RUNTIME DESTINATION bin
      LIBRARY DESTINATION lib
      ARCHIVE DESTINATION lib)
endfunction()

option(CORAL_CORE_BUILD_DEMOS "Build the CoralCore demos in demo/" ${CORAL_CORE_TOP_LEVEL})

# Minilog: prefer an existing target (the application root), then the nested submodule, then an
# explicit directory or the sibling checkout. The nested submodule is preferred for a standalone
# CoralCore checkout; the sibling form keeps the monorepo layout working.
# CORAL_BUILD_TESTS is the public test switch. Minilog defaults its own tests on whenever
# IS_HOST_PLATFORM is exported (which a top-level CoralCore does), so a standalone build with tests
# off still built and registered the Minilog suites. A top-level build follows the public switch;
# an application tree leaves Minilog's own option to the parent.
if (CORAL_CORE_TOP_LEVEL)
  set(MINILOG_BUILD_TESTS ${CORAL_BUILD_TESTS})
endif ()

if (NOT TARGET minilog)
  if (CORAL_CORE_TOP_LEVEL AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/libs/minilog/CMakeLists.txt")
    add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/libs/minilog" "${CMAKE_BINARY_DIR}/minilog")
  elseif (DEFINED CORAL_MINILOG_DIR AND EXISTS "${CORAL_MINILOG_DIR}/CMakeLists.txt")
    add_subdirectory("${CORAL_MINILOG_DIR}" "${CMAKE_BINARY_DIR}/minilog")
  elseif (EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/libs/minilog/CMakeLists.txt")
    add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/libs/minilog" "${CMAKE_BINARY_DIR}/minilog")
  else ()
    message(FATAL_ERROR
        "CoralCore needs Minilog. Add it as libs/minilog (submodule), a sibling Minilog, "
        "pass -DCORAL_MINILOG_DIR=<path>, or add the minilog target before CoralCore.")
  endif ()
endif ()

# Tests use GoogleTest. A standalone CoralCore gets it from its third_party/libgtest submodule
# (which carries its own googletest submodule); CORAL_GTEST_DIR overrides that. As a subproject,
# CoralCore deliberately does not add its own copy: the application root's third_party/libgtest is
# the one gtest target in the build. The submodule is declared with `update = none` for that reason —
# a parent project's recursive update must not download a copy that would never be used here.
if (CORAL_BUILD_TESTS)
  if (CORAL_CORE_TOP_LEVEL AND NOT TARGET gtest)
    if (DEFINED CORAL_GTEST_DIR AND EXISTS "${CORAL_GTEST_DIR}/CMakeLists.txt")
      add_subdirectory("${CORAL_GTEST_DIR}" "${CMAKE_BINARY_DIR}/gtest")
    elseif (EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/third_party/libgtest/coral/CMakeLists.txt")
      add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/third_party/libgtest/coral" "${CMAKE_BINARY_DIR}/gtest")
    else ()
      message(FATAL_ERROR
          "CoralCore tests need GoogleTest. Initialize the submodule with "
          "'git -c submodule.third_party/libgtest.update=checkout submodule update --init "
          "third_party/libgtest', pass -DCORAL_GTEST_DIR=<path>, or configure with "
          "-DCORAL_BUILD_TESTS=OFF.")
    endif ()
  elseif (NOT CORAL_CORE_TOP_LEVEL AND NOT TARGET gtest)
    message(FATAL_ERROR
        "CoralCore is a subproject: the parent project must provide the gtest target from its "
        "third_party/libgtest before adding CoralCore.")
  endif ()
endif ()

# ==================================================================================================
# Libraries
#
# The framework is four static libraries -- `utils`, `core`, `event`, `jni` -- plus the header-only
# `observer`, and this one file defines them. They share the include root, the platform branches, the
# compile flags and the export sets; a CMakeLists per directory only made those four things harder to
# see together, which is how `src/Utf.cpp` once sat in no target at all.
#
# Sources live under `src/<library>/`; a library's own private headers sit next to them
# (`src/utils/private/utils/...`) and are never installed.
# ==================================================================================================
set(CORAL_CORE_SRC "${CMAKE_CURRENT_SOURCE_DIR}/src")

# --------------------------------------------------------------------------------------------------
# One library
#
# `utils`, `core`, `event` and (where the platform has JNI) `jni` are compiled into a single archive,
# `libcoral-core.a` / `coral-core.lib` -- or `libcoral-core.so` / `coral-core.dll` when
# `CORAL_BUILD_LIBRARY_SHARED` is on. They are always used together: every consumer links `core` and `event`,
# `event` needs `core`, and both need `utils`, so four libraries only forced four copies of the same
# build settings to agree. One library is also one dependency for the projects that embed the framework.
# --------------------------------------------------------------------------------------------------
set(CORAL_CORE_PUBLIC_HDRS
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/algorithm.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/api_level.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/ashmem.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/Assert.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/Base64.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/bitset.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/ByteBuffer.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/CallStack.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/compiler.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/Panic.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/Path.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/Systrace.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/utils/Utf.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/AtomicWait.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/ConditionVariable.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/CountDownLatch.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/LockFreeMpscQueue.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/Mutex.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/Semaphore.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/SpinLock.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/TaskBase.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/ThreadSafety.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/task/ThreadUtils.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/FrameSurface.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/PixelBufferTypes.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/time/SystemClock.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/time/Stopwatch.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/event/Definitions.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/event/EventHandler.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/event/EventLooper.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/event/EventThread.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/event/Message.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/event/MessagePool.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/event/QueuedTask.h
    ${CORAL_CORE_INCLUDE_DIR}/coral/core/event/Timer.h
)
set(CORAL_CORE_PRIVATE_HDRS
    ${CORAL_CORE_SRC}/utils/private/utils/Logger.h
    ${CORAL_CORE_SRC}/utils/private/utils/ostream.h
    ${CORAL_CORE_SRC}/utils/private/utils/sstream.h
)
set(CORAL_CORE_SRCS
    # utils
    ${CORAL_CORE_SRC}/utils/api_level.cpp
    ${CORAL_CORE_SRC}/utils/ashmem.cpp
    ${CORAL_CORE_SRC}/utils/Assert.cpp
    ${CORAL_CORE_SRC}/utils/Base64.cpp
    ${CORAL_CORE_SRC}/utils/CallStack.cpp
    ${CORAL_CORE_SRC}/utils/Logger.cpp
    ${CORAL_CORE_SRC}/utils/ostream.cpp
    ${CORAL_CORE_SRC}/utils/Panic.cpp
    ${CORAL_CORE_SRC}/utils/Path.cpp
    ${CORAL_CORE_SRC}/utils/sstream.cpp
    ${CORAL_CORE_SRC}/utils/Utf.cpp
    # core
    ${CORAL_CORE_SRC}/core/task/CountDownLatch.cpp
    ${CORAL_CORE_SRC}/core/task/eintr_wrapper.h
    ${CORAL_CORE_SRC}/core/task/Semaphore.cpp
    ${CORAL_CORE_SRC}/core/task/SpinLock.cpp
    ${CORAL_CORE_SRC}/core/task/ThreadUtils.cpp
    ${CORAL_CORE_SRC}/core/time/SystemClock.cpp
    ${CORAL_CORE_SRC}/core/time/Stopwatch.cpp
    # event
    ${CORAL_CORE_SRC}/event/BlockingWait.h
    ${CORAL_CORE_SRC}/event/EventHandler.cpp
    ${CORAL_CORE_SRC}/event/EventLooper.cpp
    ${CORAL_CORE_SRC}/event/EventThread.cpp
    ${CORAL_CORE_SRC}/event/LockFreeMpscQueue.h
    ${CORAL_CORE_SRC}/event/Message.cpp
    ${CORAL_CORE_SRC}/event/MessageBuffer.h
    ${CORAL_CORE_SRC}/event/MessagePool.cpp
    ${CORAL_CORE_SRC}/event/MessageQueue.cpp
    ${CORAL_CORE_SRC}/event/Timer.cpp
    ${CORAL_CORE_SRC}/event/MessageQueue.h
)

if (ANDROID OR LINUX)
  list(APPEND CORAL_CORE_SRCS
      ${CORAL_CORE_SRC}/core/platform/linux/PosixStopwatch.h
      ${CORAL_CORE_SRC}/core/platform/linux/PosixStopwatch.cpp
  )
endif ()

if (APPLE)
  list(APPEND CORAL_CORE_SRCS
      ${CORAL_CORE_SRC}/core/platform/darwin/DarwinStopwatch.cpp
      ${CORAL_CORE_SRC}/core/platform/darwin/DarwinStopwatch.h
  )
endif ()

if (WIN32)
  list(APPEND CORAL_CORE_SRCS
      ${CORAL_CORE_SRC}/core/platform/win32/WindowsStopwatch.cpp
      ${CORAL_CORE_SRC}/core/platform/win32/WindowsStopwatch.h
  )
endif ()

if (ANDROID)
  list(APPEND CORAL_CORE_SRCS
      ${CORAL_CORE_SRC}/utils/android/Systrace.cpp
      ${CORAL_CORE_SRC}/utils/linux/Path.cpp
  )
endif ()

if (APPLE)
  # The Apple directory APIs and tracing: NSTemporaryDirectory and the Foundation search paths.
  list(APPEND CORAL_CORE_SRCS
      ${CORAL_CORE_SRC}/utils/darwin/Path.mm
      ${CORAL_CORE_SRC}/utils/darwin/Systrace.cpp
  )
endif ()

if (LINUX)
  list(APPEND CORAL_CORE_SRCS ${CORAL_CORE_SRC}/utils/linux/Path.cpp)
endif ()

if (WIN32)
  list(APPEND CORAL_CORE_SRCS ${CORAL_CORE_SRC}/utils/win32/Path.cpp)
endif ()

# JNI is host/Android-only: Android gets jni.h from the NDK, a host build needs a JDK.
set(CORAL_CORE_BUILD_JNI OFF)
if (ANDROID)
  set(CORAL_CORE_BUILD_JNI ON)
elseif (IS_HOST_PLATFORM AND NOT IOS)
  find_package(JNI QUIET)
  if (JNI_FOUND)
    set(CORAL_CORE_BUILD_JNI ON)
  else ()
    message(STATUS "CoralCore: JNI support disabled: jni.h was not found")
  endif ()
endif ()

if (CORAL_CORE_BUILD_JNI)
  list(APPEND CORAL_CORE_PUBLIC_HDRS
      ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/JniHelper.h
      ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/JniScopedByteArray.h
      ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/JniScopedRef.h
      ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/JvmEnv.h
  )
  list(APPEND CORAL_CORE_SRCS
      ${CORAL_CORE_SRC}/jni/JniHelper.cpp
      ${CORAL_CORE_SRC}/jni/JniScopedByteArray.cpp
      ${CORAL_CORE_SRC}/jni/JvmEnv.cpp
  )
  if (ANDROID)
    list(APPEND CORAL_CORE_PUBLIC_HDRS
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/AssetFileDescriptor.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/AssetManager.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/AudioFormat.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/ByteBuffer.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/ContentResolver.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/Context.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/FileDescriptor.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/InputStream.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/MediaCodec.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/MediaExtractor.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/MediaFormat.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/MediaMuxer.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/Resources.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/Surface.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/SurfaceTexture.h
        ${CORAL_CORE_INCLUDE_DIR}/coral/core/jni/android/Uri.h
    )
    list(APPEND CORAL_CORE_SRCS
        ${CORAL_CORE_SRC}/jni/android/AssetFileDescriptor.cpp
        ${CORAL_CORE_SRC}/jni/android/AssetManager.cpp
        ${CORAL_CORE_SRC}/jni/android/ByteBuffer.cpp
        ${CORAL_CORE_SRC}/jni/android/ContentResolver.cpp
        ${CORAL_CORE_SRC}/jni/android/Context.cpp
        ${CORAL_CORE_SRC}/jni/android/FileDescriptor.cpp
        ${CORAL_CORE_SRC}/jni/android/InputStream.cpp
        ${CORAL_CORE_SRC}/jni/android/MediaCodec.cpp
        ${CORAL_CORE_SRC}/jni/android/MediaExtractor.cpp
        ${CORAL_CORE_SRC}/jni/android/MediaFormat.cpp
        ${CORAL_CORE_SRC}/jni/android/MediaMuxer.cpp
        ${CORAL_CORE_SRC}/jni/android/Resources.cpp
        ${CORAL_CORE_SRC}/jni/android/Surface.cpp
        ${CORAL_CORE_SRC}/jni/android/SurfaceTexture.cpp
        ${CORAL_CORE_SRC}/jni/android/Uri.cpp
    )
  endif ()
endif ()

# --------------------------------------------------------------------------------------------------
# observer (header-only)
#
# `observer` has no source file and no dependencies, and it stays a separate INTERFACE target so a
# view-model can link only observation (through `mvvm`) without the event loop.
# --------------------------------------------------------------------------------------------------
add_library(observer INTERFACE)
target_include_directories(observer INTERFACE
    $<BUILD_INTERFACE:${CORAL_CORE_INCLUDE_DIR}>
    $<INSTALL_INTERFACE:include>
)
target_compile_features(observer INTERFACE cxx_std_20)
set_target_properties(observer PROPERTIES FOLDER Libs)

# --------------------------------------------------------------------------------------------------
# coral-core
# --------------------------------------------------------------------------------------------------
add_library(coral-core ${CORAL_CORE_LIBRARY_TYPE} ${CORAL_CORE_PUBLIC_HDRS} ${CORAL_CORE_PRIVATE_HDRS}
    ${CORAL_CORE_SRCS})
target_include_directories(coral-core
    PUBLIC $<BUILD_INTERFACE:${CORAL_CORE_INCLUDE_DIR}> $<INSTALL_INTERFACE:include>
    PRIVATE ${CORAL_CORE_SRC}/utils ${CORAL_CORE_SRC}/core ${CORAL_CORE_SRC}/event
)
set_target_properties(coral-core PROPERTIES FOLDER Libs)

target_link_libraries(coral-core PRIVATE $<BUILD_INTERFACE:minilog>)

if (WIN32)
  # shlwapi.h (GetModuleFileName); Synchronization provides WaitOnAddress and WakeByAddress*, the
  # lock-free wait primitive the event loop and the latches are built on; winmm is the multimedia timer.
  target_link_libraries(coral-core PUBLIC Shlwapi)
  target_link_libraries(coral-core PRIVATE Synchronization winmm)
endif ()

if (APPLE)
  # PUBLIC because the library is static: the framework has to reach the final executable, and every
  # consumer of the path helpers on Apple needs Foundation.
  target_link_libraries(coral-core PUBLIC "-framework Foundation")
endif ()

if (ANDROID)
  target_link_libraries(coral-core PUBLIC log android)
  target_link_libraries(coral-core PRIVATE dl)
endif ()

if (LINUX)
  target_link_libraries(coral-core PRIVATE dl)
endif ()

if (NOT WIN32)
  # The event loop uses std::thread and its public headers include <thread>, so the thread library
  # has to reach the consumer too.
  set(THREADS_PREFER_PTHREAD_FLAG ON)
  find_package(Threads REQUIRED)
  target_link_libraries(coral-core PUBLIC $<BUILD_INTERFACE:Threads::Threads>)
endif ()

if (CORAL_CORE_BUILD_JNI AND IS_HOST_PLATFORM)
  if (TARGET JNI::JNI)
    # PUBLIC propagates the JDK include directories: public headers include <jni.h>.
    target_link_libraries(coral-core PUBLIC JNI::JNI)
  elseif (JNI_INCLUDE_DIRS)
    target_include_directories(coral-core PUBLIC ${JNI_INCLUDE_DIRS})
  else ()
    message(FATAL_ERROR "JNI include directories are not available")
  endif ()
endif ()

if (MSVC)
  target_compile_options(coral-core PRIVATE $<$<CONFIG:Release>:/fp:fast>)
else ()
  target_compile_options(coral-core PRIVATE $<$<CONFIG:Release>:-ffast-math -fno-finite-math-only>)
  target_compile_options(coral-core PRIVATE -Wno-deprecated-register)
endif ()

target_compile_features(coral-core PRIVATE cxx_strong_enums)

coral_core_install(coral-core)
install(TARGETS observer)
if (CORAL_INSTALL_CMAKE_PACKAGE)
  # The CMake package (`find_package(CoralCore)`) is for a framework checkout or an SDK build; an
  # application installs the libraries and headers only.
  install(TARGETS coral-core EXPORT CoralCoreTargets)
  install(TARGETS observer EXPORT CoralCoreTargets)
  install(EXPORT CoralCoreTargets
      NAMESPACE Coral::
      DESTINATION lib/cmake/CoralCore
  )
endif ()

# ==================================================================================================
# Installation
#
# The public headers go under `include/coral/`, the one prefix every Coral framework shares, so a
# consumer writes `#include <coral/core/task/Task.h>` and cannot confuse it with another project's
# `task/`. `private/` is deliberately not installed: a private header is one module's implementation
# detail, kept next to it only so its own sources can include it.
# ==================================================================================================
install(DIRECTORY ${CORAL_CORE_INCLUDE_DIR}/coral/core DESTINATION include/coral FILES_MATCHING PATTERN "*.h")
install(DIRECTORY ${CORAL_CORE_INCLUDE_DIR}/coral/utils DESTINATION include/coral FILES_MATCHING PATTERN "*.h")

if (CORAL_BUILD_TESTS)
  add_subdirectory(tests)
endif ()

if (CORAL_CORE_BUILD_DEMOS)
  add_subdirectory(demo)
endif ()
