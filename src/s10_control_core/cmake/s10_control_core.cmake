#
# The control core of the S10 SDK: the state machine, the inputs and the
# policy, compiled into the static library s10_control_core.
#
# The sources stay in the S10 SDK directory and are compiled as they are there:
# C++17, Release, no warnings. The small files are compiled in batches, so that
# the fixed cost of a translation unit (starting the compiler, loading the
# precompiled header) is paid once per batch.
#
# S10_SDK_DIR must name the S10 SDK directory before the module is included.
# The module is included at the scope of the package's CMakeLists.txt; the
# package exports the library itself (ament_export_targets() and
# ament_export_dependencies() are macros that note the exports in the variables
# of the calling scope, so they must not be called from a function).

include("${S10_SDK_DIR}/cmake/s10_compile_settings.cmake")

option(S10_PCH "Precompile Eigen/Dense for the control core of the S10 SDK code" OFF)
option(S10_UNITY_BUILD "Compile the small files of the S10 SDK code in batches" ON)

set(_s10_src "${S10_SDK_DIR}/src")
set(_s10_state "${S10_SDK_DIR}/state_machine")

# 状态机的各个状态和参数：都很短
set(S10_CORE_STATE_SOURCES
  ${_s10_state}/parameters/s10_control_parameters.cpp
  ${_s10_src}/state_base.cpp
  ${_s10_src}/idle_state.cpp
  ${_s10_src}/standup_state.cpp
  ${_s10_src}/joint_damping_state.cpp
  ${_s10_src}/liedown_state.cpp)
# 键盘、UDP 和安全检查
set(S10_CORE_IO_SOURCES
  ${_s10_src}/keyboard_interface.cpp
  ${_s10_src}/udp_server.cpp
  ${_s10_src}/safe_controller.cpp)
# 两个用到 rclcpp 节点的文件
set(S10_CORE_NODE_SOURCES
  ${_s10_src}/state_machine_base.cpp
  ${_s10_src}/robot_interface.cpp)
# 各自包含一组很重的头文件（onnxruntime、nlohmann json、Eigen 模板）：单独编译
set(S10_CORE_OTHER_SOURCES
  ${_s10_src}/rl_control_state.cpp
  ${_s10_src}/s10_policy_runner.cpp
  ${_s10_src}/gamepad_interface.cpp)

add_library(s10_control_core STATIC
  ${S10_CORE_STATE_SOURCES}
  ${S10_CORE_IO_SOURCES}
  ${S10_CORE_NODE_SOURCES}
  ${S10_CORE_OTHER_SOURCES})
s10_library_compile_settings(s10_control_core)

# ---- precompiled header ------------------------------------------------------
# Off by default. A header with Eigen takes four seconds to build, and every
# file of the core waits for it; without it each parses Eigen itself in
# parallel (about a second and a half per file), starting as soon as make
# runs. This package builds while drdds is being configured, a window of a
# few seconds on the S10, and the files fit into it without the header but
# not with it. The header saves CPU, not time.
if(S10_PCH AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.16)
  target_precompile_headers(s10_control_core PRIVATE
    "${S10_SDK_DIR}/cmake/s10_pch_eigen.hpp")
endif()

# ---- batches -----------------------------------------------------------------

if(S10_UNITY_BUILD AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.21)
  set_property(SOURCE ${S10_CORE_STATE_SOURCES} PROPERTY UNITY_GROUP "core_states")
  set_property(SOURCE ${S10_CORE_IO_SOURCES} PROPERTY UNITY_GROUP "core_io")
  set_property(SOURCE ${S10_CORE_NODE_SOURCES} PROPERTY UNITY_GROUP "core_node")
  # 一个文件一批
  set(_n 0)
  foreach(_source IN LISTS S10_CORE_OTHER_SOURCES)
    math(EXPR _n "${_n} + 1")
    set_property(SOURCE ${_source} PROPERTY UNITY_GROUP "alone_${_n}")
  endforeach()
  set_property(TARGET s10_control_core PROPERTY UNITY_BUILD TRUE)
  set_property(TARGET s10_control_core PROPERTY UNITY_BUILD_MODE GROUP)
endif()
