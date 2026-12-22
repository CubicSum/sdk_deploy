#
# The two libraries that the C++ code of the S10 SDK compiles into, built by
# whichever CMake project is best for the build:
#
#   s10_control_core    the state machine, the inputs and the policy: no drdds
#   s10_dds_interfaces  the rclcpp endpoints and the DDS interface layer
#
# Each has its own precompiled header, built at the same time: Eigen for the
# control core, Eigen and rclcpp for the layer.
# With S10_LIBRARIES_WITH_GENERATED_HEADERS set (the drdds package sets it),
# the DDS interface layer waits only for the headers that rosidl generates and
# compiles while the code generated from them is being built. Without it (the
# package S10_sdk_deploy against an installed drdds) the layer uses drdds the
# way every consumer does.
#
# The sources stay in the S10 SDK directory and are compiled as they are
# there: C++17, Release, no warnings. The small files are compiled in batches,
# so that the fixed cost of a translation unit (starting the compiler, loading
# the precompiled header) is paid once per batch; the files that instantiate
# a rclcpp endpoint stay alone, to compile in parallel.
#
# S10_SDK_DIR must name the S10 SDK directory before the module is included.
# The module is included at the scope of the package's CMakeLists.txt; the
# package exports the libraries itself (ament_export_targets() and
# ament_export_dependencies() are macros that note the exports in the
# variables of the calling scope, so they must not be called from a function)
# and calls s10_libraries_wait_for_headers() once the target <package>_generated
# exists.

find_package(rclcpp REQUIRED)

option(S10_PCH "Precompile Eigen/Dense and rclcpp once for the S10 SDK code" ON)
option(S10_UNITY_BUILD "Compile the small files of the S10 SDK code in batches" ON)
set(BUILD_PLATFORM "x86" CACHE STRING "Target platform (x86 or arm)")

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

# 与 S10_sdk_deploy 里 main.cpp 的编译设置一致
function(s10_library_compile_settings target)
  set_target_properties(${target} PROPERTIES
    CXX_STANDARD 17
    CXX_STANDARD_REQUIRED ON)
  if(NOT CMAKE_BUILD_TYPE)
    # S10_sdk_deploy 没有指定构建类型时用 Release。这是一串按空格分开的选项，
    # 要先拆开再交给 target_compile_options()（它只按分号拆分）
    separate_arguments(_release_flags UNIX_COMMAND "${CMAKE_CXX_FLAGS_RELEASE}")
    target_compile_options(${target} PRIVATE ${_release_flags})
  endif()
  target_compile_options(${target} PRIVATE -w -fPIC)
  # 两个库和预编译头用同一组包含路径和定义：预编译头只能被设置相同的目标复用
  target_include_directories(${target} PRIVATE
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
    ${S10_SDK_DIR}/third_party/onnxruntime/${BUILD_PLATFORM}/include)
  ament_target_dependencies(${target} rclcpp)
endfunction()

# ---- the DDS interface layer -------------------------------------------------
# It comes before the control core on purpose: make starts the ready targets
# in the order they were created, and the files with an rclcpp endpoint are
# the longest of the whole build, so they must be the first to start once the
# precompiled header exists. The layer does not link the control core (that
# would hold its files back until the core is complete): rl_deploy links both.

add_library(s10_dds_interfaces STATIC
  ${S10_DDS_ENDPOINT_SOURCES}
  ${S10_DDS_SOURCES})
s10_library_compile_settings(s10_dds_interfaces)
if(S10_LIBRARIES_WITH_GENERATED_HEADERS)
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

# ---- the control core --------------------------------------------------------

add_library(s10_control_core STATIC
  ${S10_CORE_STATE_SOURCES}
  ${S10_CORE_IO_SOURCES}
  ${S10_CORE_NODE_SOURCES}
  ${S10_CORE_OTHER_SOURCES})
s10_library_compile_settings(s10_control_core)

# ---- precompiled headers -----------------------------------------------------
# Two, built at the same time on two cores. rclcpp takes three times as long
# to parse as Eigen, so the control core gets one with Eigen only: all of its
# files (only two of them use rclcpp, and they parse it themselves) compile
# while the precompiled header with rclcpp is still being built for the files
# with an endpoint. One header for both would hold the whole control core back
# until it is done, with three cores idle.
#
# S10_PCH_RCLCPP=OFF leaves rclcpp out of the header of the DDS layer as well:
# the files with an endpoint then parse it each (in parallel), and nothing
# waits for a header that takes three times as long as any of them.
option(S10_PCH_RCLCPP "Include rclcpp in the precompiled header of the DDS interface layer" ON)
if(S10_PCH AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.16)
  target_precompile_headers(s10_control_core PRIVATE
    "${S10_SDK_DIR}/cmake/s10_pch_eigen.hpp")
  if(S10_PCH_RCLCPP)
    target_precompile_headers(s10_dds_interfaces PRIVATE
      "${S10_SDK_DIR}/cmake/s10_pch.hpp")
  else()
    target_precompile_headers(s10_dds_interfaces PRIVATE
      "${S10_SDK_DIR}/cmake/s10_pch_eigen.hpp")
  endif()
endif()

# ---- batches -----------------------------------------------------------------

option(S10_ENDPOINT_BATCH_SIZE "Files with an rclcpp endpoint compiled in one translation unit (1 to 6)" 1)
set(S10_ENDPOINT_BATCH_SIZE "${S10_ENDPOINT_BATCH_SIZE}" CACHE STRING
  "Files with an rclcpp endpoint compiled in one translation unit (1 to 6)")
if(S10_UNITY_BUILD AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.21)
  set_property(SOURCE ${S10_CORE_STATE_SOURCES} PROPERTY UNITY_GROUP "core_states")
  set_property(SOURCE ${S10_CORE_IO_SOURCES} PROPERTY UNITY_GROUP "core_io")
  set_property(SOURCE ${S10_CORE_NODE_SOURCES} PROPERTY UNITY_GROUP "core_node")
  set_property(SOURCE ${S10_DDS_SOURCES} PROPERTY UNITY_GROUP "dds")
  # 一个文件一批
  set(_n 0)
  foreach(_source IN LISTS S10_CORE_OTHER_SOURCES)
    math(EXPR _n "${_n} + 1")
    set_property(SOURCE ${_source} PROPERTY UNITY_GROUP "alone_${_n}")
  endforeach()
  # 端点：每 S10_ENDPOINT_BATCH_SIZE 个文件一批。rclcpp 的实例化里有不少与消息
  # 类型无关，同一个翻译单元里只做一次；批越大并行度越低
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
  set_property(TARGET s10_control_core PROPERTY UNITY_BUILD TRUE)
  set_property(TARGET s10_control_core PROPERTY UNITY_BUILD_MODE GROUP)
  set_property(TARGET s10_dds_interfaces PROPERTY UNITY_BUILD TRUE)
  set_property(TARGET s10_dds_interfaces PROPERTY UNITY_BUILD_MODE GROUP)
endif()

# The DDS interface layer only needs the generated headers, not the libraries
# built from them: it waits for the target rosidl_batch_end() adds.
function(s10_libraries_wait_for_headers)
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
