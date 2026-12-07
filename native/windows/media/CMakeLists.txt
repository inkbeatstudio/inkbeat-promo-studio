cmake_minimum_required(VERSION 3.14)
project(inkbeat_media LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(inkbeat_media SHARED inkbeat_media.cpp ../../include/inkbeat_media.h)
target_include_directories(inkbeat_media PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/../../include")
target_compile_definitions(inkbeat_media PRIVATE UNICODE _UNICODE WIN32_LEAN_AND_MEAN NOMINMAX)
target_compile_options(inkbeat_media PRIVATE /W4 /utf-8 /EHsc)
target_link_libraries(inkbeat_media PRIVATE mfplat mfreadwrite mfuuid ole32 oleaut32 propsys winmm)

option(INKBEAT_MEDIA_SELFTEST "Build the selftest executable" OFF)
if(INKBEAT_MEDIA_SELFTEST)
  add_executable(inkbeat_media_selftest selftest.cpp)
  target_compile_definitions(inkbeat_media_selftest PRIVATE UNICODE _UNICODE WIN32_LEAN_AND_MEAN NOMINMAX)
  target_compile_options(inkbeat_media_selftest PRIVATE /W4 /utf-8 /EHsc)
  target_link_libraries(inkbeat_media_selftest PRIVATE inkbeat_media)
  set_target_properties(inkbeat_media inkbeat_media_selftest PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin"
    RUNTIME_OUTPUT_DIRECTORY_RELEASE "${CMAKE_BINARY_DIR}/bin")
endif()
