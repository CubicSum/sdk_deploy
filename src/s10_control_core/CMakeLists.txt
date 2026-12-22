cmake_minimum_required(VERSION 3.10)

project(s10_control_core)

# 设置C++标准
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# 默认构建类型
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()
# 警告忽略和编译选项
add_definitions(-w)
add_compile_options(-fPIC)

# 配置选项
set(BUILD_PLATFORM "x86" CACHE STRING "Target platform (x86 or arm)")
# 预编译头：Eigen 只解析一次，而不是每个 .cpp 各解析一次。
# CMake 按源目录解析不带路径的写法（如 "Eigen/Dense"），所以要指向一个真实存在的头文件
option(S10_PCH "Precompile Eigen/Dense for the S10 control core" ON)

# 查找依赖包
find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)

# 源码仍然放在 S10 SDK 目录里；这个包只编译其中不依赖 drdds 消息的部分，
# 这样 colcon 可以在 drdds 还在生成代码的同时编译它
set(S10_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../S10_sdk_deploy")
set(THIRD_PARTY ${S10_SDK_DIR}/third_party)

include_directories(
  ${S10_SDK_DIR}/include/types
  ${S10_SDK_DIR}/include/utils
  ${S10_SDK_DIR}/interface/robot
  ${S10_SDK_DIR}/interface/user_command
  ${S10_SDK_DIR}/interface/network
  ${S10_SDK_DIR}/state_machine
  ${S10_SDK_DIR}/run_policy
  ${THIRD_PARTY}/eigen/
  ${THIRD_PARTY}/gamepad/include
  ${THIRD_PARTY}/onnxruntime/${BUILD_PLATFORM}/include
)

# 状态机、键盘/手柄输入、策略推理和安全检查
set(S10_CORE_SRC
  state_machine/parameters/s10_control_parameters.cpp
  src/robot_interface.cpp
  src/state_base.cpp
  src/state_machine_base.cpp
  src/idle_state.cpp
  src/standup_state.cpp
  src/joint_damping_state.cpp
  src/liedown_state.cpp
  src/rl_control_state.cpp
  src/s10_policy_runner.cpp
  src/safe_controller.cpp
  src/keyboard_interface.cpp
  src/gamepad_interface.cpp
  src/udp_server.cpp
)
set(S10_CORE_SOURCES "")
foreach(_src ${S10_CORE_SRC})
  list(APPEND S10_CORE_SOURCES "${S10_SDK_DIR}/${_src}")
endforeach()

add_library(${PROJECT_NAME} STATIC ${S10_CORE_SOURCES})

ament_target_dependencies(${PROJECT_NAME}
  rclcpp
)

if(S10_PCH AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.16)
  target_precompile_headers(${PROJECT_NAME} PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/cmake/s10_pch.hpp"
  )
endif()

install(TARGETS ${PROJECT_NAME}
  EXPORT export_${PROJECT_NAME}
  ARCHIVE DESTINATION lib
)

ament_export_targets(export_${PROJECT_NAME} HAS_LIBRARY_TARGET)
ament_export_dependencies(rclcpp)

ament_package()
