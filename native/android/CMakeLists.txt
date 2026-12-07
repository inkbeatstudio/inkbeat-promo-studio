cmake_minimum_required(VERSION 3.18)
project(inkbeat_media LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_library(inkbeat_media SHARED inkbeat_media_android.cpp)
target_include_directories(inkbeat_media PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../include")
target_compile_options(inkbeat_media PRIVATE -O2 -Wall -Wextra -fvisibility=hidden)
target_link_libraries(inkbeat_media PRIVATE mediandk aaudio log)
target_link_options(inkbeat_media PRIVATE "-Wl,-z,max-page-size=16384")
