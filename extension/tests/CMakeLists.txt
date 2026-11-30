# Unit tests of the extension's pure C++ parts (no Godot needed):
#
#   cmake -S extension/tests -B extension/tests/build -DCMAKE_BUILD_TYPE=Release
#   cmake --build extension/tests/build -j && ./extension/tests/build/audio_test
#
# audio_test plays real matches through sim-core, plans and mixes their audio with the clips in
# app/audio, and checks sample-exact sync, loudness and the limiter. With an output folder as
# argument it also writes one WAV per mode there, to listen to.
cmake_minimum_required(VERSION 3.22)
project(arena_extension_tests LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../../sim-core ${CMAKE_BINARY_DIR}/sim-core EXCLUDE_FROM_ALL)

add_executable(audio_test audio_test.cpp ../src/audio_plan.cpp ../src/audio_mixer.cpp)
target_include_directories(audio_test PRIVATE ../src)
target_link_libraries(audio_test PRIVATE arena_core)
target_compile_definitions(audio_test PRIVATE ARENA_AUDIO_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../../app/audio")
if(NOT MSVC)
	target_compile_options(audio_test PRIVATE -Wall -Wextra -Werror)
endif()

add_executable(yuv_test yuv_test.cpp)
target_include_directories(yuv_test PRIVATE ../src)
