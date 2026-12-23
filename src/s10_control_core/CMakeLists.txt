cmake_minimum_required(VERSION 3.10)

project(s10_control_core)

find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)

# The sources stay in the S10 SDK directory. This package compiles the part of
# the SDK's C++ code that does not need the messages of drdds, so it does not
# depend on drdds and colcon builds it at the same time as drdds: its files
# compile while drdds is still being configured and its code is being
# generated, when the other cores would be idle.
# The DDS interface layer of the SDK is compiled by drdds, see
# ../drdds/cmake/s10_dds_interfaces.cmake.
set(S10_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../S10_sdk_deploy")
# With -DS10_BIG_CORES=AUTO (or a list of CPUs for taskset) the compilers of
# this package run on the big cores of the onboard computer only; off by
# default. It must come before the targets are defined.
include("${S10_SDK_DIR}/cmake/s10_compile_settings.cmake")
s10_compiles_on_big_cores()
include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/s10_control_core.cmake")

# The library of the SDK's interface directory (the gamepad SDK and the user
# commands, S10_sdk_deploy/interface) is built here for the same reason: it
# needs neither drdds nor anything built in this package, and compiling it
# in the turn of s10_sdk_deploy, the last package, would extend the end of
# the build. Its CMakeLists.txt is the SDK's own, run from here.
set(THIRD_PARTY "${S10_SDK_DIR}/third_party")
add_subdirectory("${S10_SDK_DIR}/interface" "${CMAKE_CURRENT_BINARY_DIR}/interface")

install(TARGETS s10_control_core interface
  EXPORT export_${PROJECT_NAME}
  ARCHIVE DESTINATION lib
)

ament_export_targets(export_${PROJECT_NAME} HAS_LIBRARY_TARGET)
ament_export_dependencies(rclcpp)

ament_package()
