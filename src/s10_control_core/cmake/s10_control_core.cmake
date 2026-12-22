#
# The control core of the S10 SDK: the state machine, the inputs and the
# policy, compiled into the static library s10_control_core.
#
# The sources stay in the S10 SDK directory and are compiled as they are there:
# C++17, Release, no warnings. The small files are compiled in batches, so that
# the fixed cost of a translation unit (starting the compiler, parsing the
# headers) is paid once per batch.
#
# S10_SDK_DIR must name the S10 SDK directory before the module is included.
# The module is included at the scope of the package's CMakeLists.txt; the
# package exports the library itself (ament_export_targets() and
# ament_export_dependencies() are macros that note the exports in the variables
# of the calling scope, so they must not be called from a function).

include("${S10_SDK_DIR}/cmake/s10_compile_settings.cmake")

option(S10_PCH "Precompile Eigen/Dense for the control core of the S10 SDK code" OFF)
option(S10_UNITY_BUILD "Compile the small files of the S10 SDK code in batches" ON)

# ---- the precompiled header of the DDS interface layer (an experiment) -------
# The files of the SDK with an rclcpp endpoint are the longest of the build,
# and they can start only once drdds has generated its code, at the end of its
# configure run. Parsing rclcpp is a fifth of the time of each of them. With
# S10_DDS_PCH this package, built at the same time as drdds, compiles the
# header with rclcpp for those files while drdds is being configured, so that
# the header is there when they start. drdds takes the header from this
# package's build directory through its include path (see
# ../drdds/cmake/s10_dds_interfaces.cmake); when it is not there, or when GCC
# rejects it because a macro or an option of the compile differs, those files
# parse rclcpp themselves, as they would without this.
#
# The header is compiled with the settings of the layer: the settings that
# s10_library_compile_settings() gives a target, and the macros and include
# paths that rclcpp gives every target that links it. Those are the same
# installed targets here as in drdds, and CMake evaluates them when it
# generates the build (rclcpp.cmake below), so that they are the ones on the
# command line of the layer. ROS_PACKAGE_NAME, which ament_cmake_ros defines
# with the name of the package that compiles the layer, is added by hand. GCC
# uses a precompiled header only when every macro and every option of the
# compile is the one it was compiled with; when one differs it says so and
# compiles the header as text. The header is first in the build of this
# package, so that it starts at once. cmake/build_pch.cmake runs the compiler.
#
# Off by default. On the arm64 runner of the bench (four cores) the header is
# built in 13.7 s while contending with the files of this package and with
# the generators of drdds, a 274 MB file: the build took 6 s longer with it
# than without. It could pay on the S10, with eight cores, when the header is
# ready before the files of the layer start and nothing else waits for it:
# -DS10_DDS_PCH=ON, measured with the bench (tag no_dds_pch is without it).
option(S10_DDS_PCH "Compile the header with rclcpp for the DDS interface layer of the S10 SDK" OFF)
if(S10_DDS_PCH)
  if(TARGET rclcpp::rclcpp)
    set(_dds_pch_rclcpp rclcpp::rclcpp)
  else()
    set(_dds_pch_rclcpp rclcpp)
  endif()
  # ament_cmake_ros, loaded by the generator modules of rosidl, defines
  # ROS_PACKAGE_NAME with the name of the package that compiles the layer; the
  # header has to be compiled with the same macro
  set(S10_DDS_PCH_PACKAGE "drdds")
  set(S10_DDS_PCH_DIR "${CMAKE_CURRENT_BINARY_DIR}/dds_pch")
  set(S10_DDS_PCH_HEADER "${S10_DDS_PCH_DIR}/s10_rclcpp_pch.hpp")
  set(S10_DDS_PCH_FILE "${S10_DDS_PCH_HEADER}.gch")
  file(MAKE_DIRECTORY "${S10_DDS_PCH_DIR}")
  configure_file("${S10_SDK_DIR}/cmake/s10_pch_rclcpp.hpp" "${S10_DDS_PCH_HEADER}" COPYONLY)
  if(CMAKE_BUILD_TYPE)
    set(_dds_pch_config_flags "${CMAKE_CXX_FLAGS_${CMAKE_BUILD_TYPE}}")
  else()
    # S10_sdk_deploy does not set a build type: Release, as s10_library_compile_settings()
    set(_dds_pch_config_flags "${CMAKE_CXX_FLAGS_RELEASE}")
  endif()
  file(GENERATE OUTPUT "${S10_DDS_PCH_DIR}/rclcpp.cmake" CONTENT
    "set(S10_DDS_PCH_RCLCPP_DEFINES \"$<TARGET_PROPERTY:${_dds_pch_rclcpp},INTERFACE_COMPILE_DEFINITIONS>\")\nset(S10_DDS_PCH_RCLCPP_INCLUDE_DIRS \"$<TARGET_PROPERTY:${_dds_pch_rclcpp},INTERFACE_INCLUDE_DIRECTORIES>\")\n")
  add_custom_command(OUTPUT "${S10_DDS_PCH_FILE}"
    COMMAND "${CMAKE_COMMAND}"
            "-DS10_DDS_PCH_COMPILER=${CMAKE_CXX_COMPILER}"
            "-DS10_DDS_PCH_LAUNCHER=${CMAKE_CXX_COMPILER_LAUNCHER}"
            "-DS10_DDS_PCH_CXX_FLAGS=${CMAKE_CXX_FLAGS}"
            "-DS10_DDS_PCH_CONFIG_FLAGS=${_dds_pch_config_flags}"
            "-DS10_DDS_PCH_DEFINES=${S10_DDS_PCH_DIR}/rclcpp.cmake"
            "-DS10_DDS_PCH_PACKAGE=${S10_DDS_PCH_PACKAGE}"
            "-DS10_DDS_PCH_HEADER=${S10_DDS_PCH_HEADER}"
            "-DS10_DDS_PCH_FILE=${S10_DDS_PCH_FILE}"
            -P "${S10_SDK_DIR}/cmake/build_pch.cmake"
    DEPFILE "${S10_DDS_PCH_FILE}.d"
    COMMENT "Precompiling rclcpp for the DDS interface layer of the S10 SDK"
    VERBATIM)
  add_custom_target(s10_dds_pch ALL DEPENDS "${S10_DDS_PCH_FILE}")
endif()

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
