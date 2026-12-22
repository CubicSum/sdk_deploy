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
include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/s10_control_core.cmake")

install(TARGETS s10_control_core
  EXPORT export_${PROJECT_NAME}
  ARCHIVE DESTINATION lib
)

ament_export_targets(export_${PROJECT_NAME} HAS_LIBRARY_TARGET)
ament_export_dependencies(rclcpp)

ament_package()
