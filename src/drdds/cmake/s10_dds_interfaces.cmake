#
# DDS interface layer of the S10 SDK, built with the drdds package.
#
# These files include the headers that rosidl generates for drdds. The
# libraries built from the generated code are not needed until rl_deploy is
# linked. Compiled here, they start as soon as the headers exist and compile
# while the drdds libraries are built, instead of after the whole package.
# The package s10_sdk_deploy keeps main() and the link.
#
# The sources stay in the S10 SDK directory and are compiled as they are
# there: C++17, Release, no warnings.
#
# In the CMakeLists.txt of the drdds package:
#   include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/s10_dds_interfaces.cmake")
#       before rosidl_generate_interfaces(), so that this target comes first
#   s10_dds_interfaces_wait_for_headers()
#       after rosidl_batch_end()

set(S10_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../S10_sdk_deploy")

find_package(rclcpp REQUIRED)
find_package(std_msgs REQUIRED)

option(S10_PCH "Precompile Eigen/Dense and rclcpp for the S10 SDK targets" ON)

add_library(s10_dds_interfaces STATIC
  ${S10_SDK_DIR}/src/s10_deploy.cpp
  ${S10_SDK_DIR}/src/dds_interface.cpp
  ${S10_SDK_DIR}/src/s10_interface.cpp
  ${S10_SDK_DIR}/src/dds_command_interface.cpp
  ${S10_SDK_DIR}/src/dds_endpoint_joints_cmd.cpp
  ${S10_SDK_DIR}/src/dds_endpoint_joints_data.cpp
  ${S10_SDK_DIR}/src/dds_endpoint_imu_data.cpp
  ${S10_SDK_DIR}/src/dds_endpoint_battery_data.cpp
  ${S10_SDK_DIR}/src/dds_endpoint_steer.cpp
  ${S10_SDK_DIR}/src/dds_endpoint_gamepad_key.cpp
  ${S10_SDK_DIR}/src/qw_state_machine.cpp
)

# 与 S10_sdk_deploy 里的编译设置一致
set_target_properties(s10_dds_interfaces PROPERTIES
  CXX_STANDARD 17
  CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
  # S10_sdk_deploy 没有指定构建类型时用 Release。这是一串按空格分开的选项，
  # 要先拆开再交给 target_compile_options()（它只按分号拆分）
  separate_arguments(_release_flags UNIX_COMMAND "${CMAKE_CXX_FLAGS_RELEASE}")
  target_compile_options(s10_dds_interfaces PRIVATE ${_release_flags})
endif()
target_compile_options(s10_dds_interfaces PRIVATE -w -fPIC)

target_include_directories(s10_dds_interfaces PRIVATE
  ${S10_SDK_DIR}
  ${S10_SDK_DIR}/include/types
  ${S10_SDK_DIR}/include/utils
  ${S10_SDK_DIR}/interface/robot
  ${S10_SDK_DIR}/interface/user_command
  ${S10_SDK_DIR}/interface/network
  ${S10_SDK_DIR}/state_machine
  ${S10_SDK_DIR}/run_policy
  ${S10_SDK_DIR}/third_party/eigen
  ${S10_SDK_DIR}/third_party/gamepad/include
  # 本包生成的头文件
  ${CMAKE_CURRENT_BINARY_DIR}/rosidl_generator_cpp
  ${CMAKE_CURRENT_BINARY_DIR}/rosidl_generator_c
)

ament_target_dependencies(s10_dds_interfaces
  rclcpp
  std_msgs
)

# Eigen 和 rclcpp 只解析一次（S10_sdk_deploy/cmake/s10_pch.hpp）
if(S10_PCH AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.16)
  target_precompile_headers(s10_dds_interfaces PRIVATE
    "${S10_SDK_DIR}/cmake/s10_pch.hpp")
endif()

install(TARGETS s10_dds_interfaces
  EXPORT export_s10_dds_interfaces
  ARCHIVE DESTINATION lib)

# 这两行必须在本文件的作用域里（宏往所在作用域的变量里登记导出集，放进函数里会随函数一起消失）
ament_export_targets(export_s10_dds_interfaces HAS_LIBRARY_TARGET)
ament_export_dependencies(rclcpp std_msgs)

function(s10_dds_interfaces_wait_for_headers)
  if(NOT TARGET s10_dds_interfaces)
    return()
  endif()
  # 只等生成的头文件，不等 drdds 的库
  if(TARGET ${PROJECT_NAME}_generated)
    add_dependencies(s10_dds_interfaces ${PROJECT_NAME}_generated)
  else()
    # 没有批处理（ROSIDL_BATCH=OFF）：头文件由 rosidl_generator_cpp 的库产出
    add_dependencies(s10_dds_interfaces ${PROJECT_NAME}__rosidl_generator_cpp)
  endif()
endfunction()
