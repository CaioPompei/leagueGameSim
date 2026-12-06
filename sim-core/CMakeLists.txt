cmake_minimum_required(VERSION 3.22)
project(arena_sim_core LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_C_STANDARD 17)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# Determinism: never fuse multiply-add (ARM compilers do it by default) and never use fast-math.
if(MSVC)
	add_compile_options(/fp:precise)
else()
	add_compile_options(-ffp-contract=off -fno-fast-math)
endif()

set(BOX2D_SAMPLES OFF CACHE BOOL "" FORCE)
set(BOX2D_UNIT_TESTS OFF CACHE BOOL "" FORCE)
set(BOX2D_BENCHMARKS OFF CACHE BOOL "" FORCE)
set(BOX2D_DOCS OFF CACHE BOOL "" FORCE)
set(BOX2D_VALIDATE OFF CACHE BOOL "" FORCE)
add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../third_party/box2d ${CMAKE_BINARY_DIR}/box2d EXCLUDE_FROM_ALL)

option(ARENA_SANITIZE "Build with AddressSanitizer + UBSan" OFF)
if(ARENA_SANITIZE AND NOT MSVC)
	add_compile_options(-fsanitize=address,undefined -fno-omit-frame-pointer)
	add_link_options(-fsanitize=address,undefined)
endif()

add_library(arena_core STATIC
	src/simulation.cpp
	src/systems.cpp
	src/modes.cpp
	src/brain.cpp
	src/social.cpp
	src/json.cpp
	src/schema.cpp
	src/pattern.cpp
	src/content.cpp)
target_include_directories(arena_core PUBLIC include)
target_link_libraries(arena_core PUBLIC box2d)
if(NOT MSVC)
	target_compile_options(arena_core PRIVATE -Wall -Wextra)
endif()

add_executable(arena_tests tests/test_main.cpp tests/test_content.cpp)
target_link_libraries(arena_tests PRIVATE arena_core)
target_compile_definitions(arena_tests PRIVATE
	ARENA_GOLDEN_FILE="${CMAKE_CURRENT_SOURCE_DIR}/tests/golden_hashes.txt"
	ARENA_SCHEMA_DIR="${CMAKE_CURRENT_SOURCE_DIR}/schemas"
	ARENA_CONTENT_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../app/content")

add_executable(arena_cli tools/arena_cli.cpp)
target_link_libraries(arena_cli PRIVATE arena_core)

enable_testing()
add_test(NAME arena_tests COMMAND arena_tests)

add_executable(arena_stats tools/arena_stats.cpp)
target_link_libraries(arena_stats PRIVATE arena_core)
