#
# The DDS interface layer of the S10 SDK: the rclcpp endpoints and the files
# around them, compiled into the static library s10_dds_interfaces.
#
# It is compiled by the drdds package, which sets S10_INTERFACES_WITH_GENERATED_HEADERS
# before including this module: the layer then waits only for the headers that
# rosidl generates and compiles while the code generated from them is being
# built. Without it (the package S10_sdk_deploy against an installed drdds)
# the layer uses drdds the way every consumer does.
#
# The sources stay in the S10 SDK directory and are compiled as they are
# there: C++17, Release, no warnings. The files without an endpoint are
# compiled in one batch. The files that instantiate an rclcpp endpoint are
# compiled S10_ENDPOINT_BATCH_SIZE per translation unit: much of what rclcpp
# instantiates for an endpoint does not depend on the message type, so several
# endpoints in one translation unit cost far less than apart; the larger the
# batch, the fewer translation units run in parallel. The layer has no
# precompiled header by default, see S10_PCH_DDS_LAYER.
#
# S10_SDK_DIR must name the S10 SDK directory before the module is included.
# The module is included at the scope of the package's CMakeLists.txt; the
# package exports the library itself (ament_export_targets() and
# ament_export_dependencies() are macros that note the exports in the variables
# of the calling scope, so they must not be called from a function)
# and calls s10_dds_interfaces_wait_for_headers() once the target
# <package>_generated exists.

include("${S10_SDK_DIR}/cmake/s10_compile_settings.cmake")

find_package(rclcpp REQUIRED)

option(S10_UNITY_BUILD "Compile the small files of the S10 SDK code in batches" ON)

set(_s10_src "${S10_SDK_DIR}/src")

# DDS 接口层里不实例化 rclcpp 端点的文件
set(S10_DDS_SOURCES
  ${_s10_src}/s10_deploy.cpp
  ${_s10_src}/dds_interface.cpp
  ${_s10_src}/s10_interface.cpp
  ${_s10_src}/dds_command_interface.cpp
  ${_s10_src}/qw_state_machine.cpp)
# 每个话题的 rclcpp 端点（见 interface/robot/hardware/dds_endpoints.hpp）
set(S10_DDS_ENDPOINT_SOURCES
  ${_s10_src}/dds_endpoint_joints_cmd.cpp
  ${_s10_src}/dds_endpoint_joints_data.cpp
  ${_s10_src}/dds_endpoint_imu_data.cpp
  ${_s10_src}/dds_endpoint_battery_data.cpp
  ${_s10_src}/dds_endpoint_steer.cpp
  ${_s10_src}/dds_endpoint_gamepad_key.cpp)

# ---- the DDS interface layer -------------------------------------------------
# The files with an rclcpp endpoint are the longest of the whole build, so
# they are the first to start once make runs: the target is created before the
# targets of rosidl.

add_library(s10_dds_interfaces STATIC
  ${S10_DDS_ENDPOINT_SOURCES}
  ${S10_DDS_SOURCES})
s10_library_compile_settings(s10_dds_interfaces)
if(S10_INTERFACES_WITH_GENERATED_HEADERS)
  # 本包生成的头文件；生成的库由使用方链接（rl_deploy）
  target_include_directories(s10_dds_interfaces PRIVATE
    ${CMAKE_CURRENT_BINARY_DIR}/rosidl_generator_cpp
    ${CMAKE_CURRENT_BINARY_DIR}/rosidl_generator_c)
  ament_target_dependencies(s10_dds_interfaces std_msgs)
else()
  ament_target_dependencies(s10_dds_interfaces
    std_msgs
    drdds
  )
endif()

# ---- precompiled header ------------------------------------------------------
# Off by default. A header with rclcpp takes three times as long to build as
# any translation unit of the layer, and all of them would wait for it; a
# header with Eigen only still holds them back for as long as it saves each.
# Without a header every file parses what it needs itself, in parallel, and
# starts as soon as make runs (the layer only waits for the generated
# headers). With one endpoint per translation unit there are seven units that
# all parse rclcpp, and then the header is worth its build time:
# -DS10_ENDPOINT_BATCH_SIZE=1 -DS10_PCH_DDS_LAYER=ON.
option(S10_PCH_DDS_LAYER "Precompile Eigen/Dense and rclcpp for the DDS interface layer of the S10 SDK code" OFF)
if(S10_PCH_DDS_LAYER AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.16)
  target_precompile_headers(s10_dds_interfaces PRIVATE
    "${S10_SDK_DIR}/cmake/s10_pch.hpp")
endif()

# ---- batches -----------------------------------------------------------------

# (a number, so not option(): that would make it a boolean)
set(S10_ENDPOINT_BATCH_SIZE "2" CACHE STRING
  "Files with an rclcpp endpoint compiled in one translation unit (1 to 6)")
if(S10_UNITY_BUILD AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.21)
  set_property(SOURCE ${S10_DDS_SOURCES} PROPERTY UNITY_GROUP "dds")
  # 端点：每 S10_ENDPOINT_BATCH_SIZE 个文件一批。rclcpp 的实例化里有不少与消息类型无关，
  # 同一个翻译单元里只做一次，批越大并行度越低。实测（GCC 13，-O3）：一个翻译单元的固定开销
  # 约 5.5 秒（解析 rclcpp 和 Eigen、与消息类型无关的实例化和优化），每多一个端点约 3 秒；
  # 6 个端点、每 2 个一批是单元最短的一档（3 个单元，各 10–13 秒），正好放进真机的 4 个大核；
  # 每 3 个一批少花 CPU，只在核少到 4 个翻译单元放不下时更快
  if(S10_ENDPOINT_BATCH_SIZE LESS 1)
    set(S10_ENDPOINT_BATCH_SIZE 1)
  endif()
  set(_group 0)
  set(_in_group "${S10_ENDPOINT_BATCH_SIZE}")
  foreach(_source IN LISTS S10_DDS_ENDPOINT_SOURCES)
    if(NOT _in_group LESS "${S10_ENDPOINT_BATCH_SIZE}")
      math(EXPR _group "${_group} + 1")
      set(_in_group 0)
    endif()
    set_property(SOURCE ${_source} PROPERTY UNITY_GROUP "endpoint_${_group}")
    math(EXPR _in_group "${_in_group} + 1")
  endforeach()
  set_property(TARGET s10_dds_interfaces PROPERTY UNITY_BUILD TRUE)
  set_property(TARGET s10_dds_interfaces PROPERTY UNITY_BUILD_MODE GROUP)
endif()

# The DDS interface layer only needs the generated headers, not the libraries
# built from them: it waits for the target rosidl_batch_end() adds.
function(s10_dds_interfaces_wait_for_headers)
  if(NOT TARGET s10_dds_interfaces)
    return()
  endif()
  if(TARGET ${PROJECT_NAME}_generated)
    add_dependencies(s10_dds_interfaces ${PROJECT_NAME}_generated)
  elseif(TARGET ${PROJECT_NAME}__rosidl_generator_cpp)
    # 没有批处理（ROSIDL_BATCH=OFF）：头文件由 rosidl_generator_cpp 的命令产出，
    # 等它的库目标即等到头文件
    add_dependencies(s10_dds_interfaces ${PROJECT_NAME}__rosidl_generator_cpp)
  endif()
endfunction()
