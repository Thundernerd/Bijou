# Nothing is compiled: LG's Flutter tool ships whatever <package>_bundled_libraries lists into the
# app's lib/, where BinaryLocator finds the engine. The arm7 build is static, so the TV's glibc
# doesn't matter, and every webOS TV runs 32-bit ARM userland.

cmake_minimum_required(VERSION 3.18)
project(torrserver_flutter LANGUAGES CXX)

set(TORRSERVER_ARCHIVE "${CMAKE_CURRENT_SOURCE_DIR}/../binaries/torrserver-linux-arm7.tar.gz")
set(TORRSERVER_NAME "torrserver-linux-arm7")
# MatriX.147's TorrServer-linux-arm7
set(TORRSERVER_SHA256 "2c70daa57ebbc390024ef5276bdf2dda905ea1cb6e61eb791ba2c706b1505f16")
set(TORRSERVER_DIR "${CMAKE_CURRENT_BINARY_DIR}/engine")
set(TORRSERVER_BIN "${TORRSERVER_DIR}/${TORRSERVER_NAME}")

if(NOT EXISTS "${TORRSERVER_ARCHIVE}")
  message(FATAL_ERROR "The TV's torrent engine is missing: ${TORRSERVER_ARCHIVE}")
endif()

file(MAKE_DIRECTORY "${TORRSERVER_DIR}")
file(ARCHIVE_EXTRACT INPUT "${TORRSERVER_ARCHIVE}" DESTINATION "${TORRSERVER_DIR}")
if(NOT EXISTS "${TORRSERVER_BIN}")
  message(FATAL_ERROR "${TORRSERVER_ARCHIVE} holds no ${TORRSERVER_NAME}")
endif()
file(SHA256 "${TORRSERVER_BIN}" TORRSERVER_GOT)
if(NOT TORRSERVER_GOT STREQUAL TORRSERVER_SHA256)
  message(FATAL_ERROR "${TORRSERVER_NAME} is not the build expected here (sha256 ${TORRSERVER_GOT})")
endif()

set(torrserver_flutter_bundled_libraries
  "${TORRSERVER_BIN}"
  PARENT_SCOPE
)
