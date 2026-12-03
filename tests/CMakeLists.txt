# ==================================================================================================
# Tests
#
# One file for the three suites: each is a standalone executable registered with CTest, named after
# what it covers. They link the library they test, so the include root comes through that target.
# ==================================================================================================

add_executable(tests_Observer core/tests_Observer.cpp core/test_main.cpp)
target_link_libraries(tests_Observer PRIVATE observer coral-core gtest)
set_target_properties(tests_Observer PROPERTIES FOLDER Tests)
add_test(NAME tests_Observer COMMAND tests_Observer)

add_executable(test_utils utils/test_main.cpp utils/test_JobSystem.cpp utils/test_Utf.cpp)
target_link_libraries(test_utils PRIVATE coral-core gtest)
set_target_properties(test_utils PROPERTIES FOLDER Tests)
add_test(NAME test_utils COMMAND test_utils)

# The event suite is a white-box test: it includes the loop's own building blocks (`BlockingWait.h`,
# the queue and the buffer), which live next to the sources rather than in the public include root.
add_executable(tests_EventLoop event/tests_EventLoop.cpp)
target_link_libraries(tests_EventLoop PRIVATE coral-core)
target_include_directories(tests_EventLoop PRIVATE ${CORAL_CORE_SRC}/event)
if (WIN32)
  # `BlockingWait.h` is header-only over WaitOnAddress/WakeByAddress*, so the executable that
  # includes it names the library too: a shared `event` resolves its own private dependencies into the
  # DLL and does not propagate them.
  target_link_libraries(tests_EventLoop PRIVATE Synchronization)
elseif (NOT APPLE)
  find_package(Threads REQUIRED)
  target_link_libraries(tests_EventLoop PRIVATE Threads::Threads)
endif ()
set_target_properties(tests_EventLoop PROPERTIES FOLDER Tests)
add_test(NAME tests_EventLoop COMMAND tests_EventLoop)