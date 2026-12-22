#
# How the C++ code of the S10 SDK is compiled when a package of this repository
# compiles it into libraries. Two packages do that, each with its own module:
#
#   s10_control_core    src/s10_control_core/cmake/s10_control_core.cmake
#                       the state machine, the inputs and the policy: no drdds
#   drdds               src/drdds/cmake/s10_dds_interfaces.cmake
#                       the rclcpp endpoints and the DDS interface layer
#
# S10_SDK_DIR must name the S10 SDK directory before this file is included.

include_guard()

set(BUILD_PLATFORM "x86" CACHE STRING "Target platform (x86 or arm)")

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
  # 库和预编译头用同一组包含路径和定义：预编译头只能被设置相同的目标复用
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
