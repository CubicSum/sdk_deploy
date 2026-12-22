#
# The control core of the S10 SDK: the state machine, the inputs and the
# policy, compiled into the static library s10_control_core.
#
# The sources stay in the S10 SDK directory and are compiled as they are there:
# C++17, Release, no warnings. The small files are compiled in batches, so that
# the fixed cost of a translation unit (starting the compiler, parsing the
# headers) is paid once per batch.
#
# There is no precompiled header. A header with Eigen takes four seconds to
# build on the arm64 runner of the bench, and every file of the core would wait
# for it; without it each parses Eigen itself in parallel, starting as soon as
# make runs. The same holds for a header with rclcpp for the files with an
# endpoint: 13 s to build, a 274 MB file, and the build took 6 s longer with
# it. A precompiled header saves CPU, not time, on a machine that compiles
# everything at once.
#
# S10_SDK_DIR must name the S10 SDK directory before the module is included.
# The module is included at the scope of the package's CMakeLists.txt; the
# package exports the library itself (ament_export_targets() and
# ament_export_dependencies() are macros that note the exports in the variables
# of the calling scope, so they must not be called from a function).

include("${S10_SDK_DIR}/cmake/s10_compile_settings.cmake")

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
