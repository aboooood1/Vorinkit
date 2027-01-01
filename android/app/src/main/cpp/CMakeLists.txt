# Builds libvorinkit_lame.so: the JNI wrapper in this directory plus the
# LAME 3.100 encoder sources (LGPL-2.0+). The LAME tree is not vendored;
# the CI workflow downloads it into third_party/lame-3.100 before the build
# (see .github/workflows/build-apk.yml).
cmake_minimum_required(VERSION 3.22.1)
project(vorinkit_lame C)

set(LAME_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../third_party/lame-3.100")
if(NOT EXISTS "${LAME_DIR}/libmp3lame/lame.c")
    message(FATAL_ERROR "LAME sources not found at ${LAME_DIR}")
endif()

file(GLOB LAME_SOURCES
    "${LAME_DIR}/libmp3lame/*.c"
    "${LAME_DIR}/mpglib/*.c")

add_library(vorinkit_lame SHARED
    vorinkit_lame.c
    ${LAME_SOURCES})

target_include_directories(vorinkit_lame PRIVATE
    "${LAME_DIR}/include"
    "${LAME_DIR}/libmp3lame"
    "${LAME_DIR}/mpglib")

# LAME is normally built through autoconf, which writes config.h. These are
# the defines a bionic/NDK build needs in place of that file.
target_compile_definitions(vorinkit_lame PRIVATE
    STDC_HEADERS=1
    HAVE_STRING_H=1
    HAVE_MEMCPY=1
    HAVE_STRCHR=1
    HAVE_ERRNO_H=1
    HAVE_FCNTL_H=1
    HAVE_LIMITS_H=1
    HAVE_UNISTD_H=1
    HAVE_INTTYPES_H=1
    HAVE_STDINT_H=1
    HAVE_SYS_TYPES_H=1
    HAVE_SYS_STAT_H=1
    ieee754_float32_t=float)

target_compile_options(vorinkit_lame PRIVATE
    -O3
    -Wno-implicit-function-declaration
    -Wno-int-conversion
    -Wno-incompatible-function-pointer-types
    -Wno-incompatible-library-redeclaration
    -Wno-deprecated-non-prototype)

target_link_libraries(vorinkit_lame PRIVATE log m)
