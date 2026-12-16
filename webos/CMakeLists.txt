cmake_minimum_required(VERSION 3.19)
project(runner LANGUAGES CXX)

# LG's tool writes the whole build graph per build; this folder is never built in place (see
# webos/README.md).
include(${CMAKE_CURRENT_SOURCE_DIR}/flutter/ephemeral/webos_build.cmake)

# The torrent engine loses its executable bit in LG's packaging; tool/webos/build.sh restores it
# (and the app re-marks it at runtime).
