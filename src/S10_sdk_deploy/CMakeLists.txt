cmake_minimum_required(VERSION 3.10)

project(s10_sdk_deploy)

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
# 预编译头：Eigen 和 rclcpp 只解析一次（cmake/s10_pch.hpp），而不是每个 .cpp 各解析一次。
# CMake 按源目录解析不带路径的写法（如 "Eigen/Dense"），所以要指向一个真实存在的头文件
option(S10_PCH "Precompile Eigen/Dense and rclcpp for the S10 SDK targets" ON)

if(BUILD_PLATFORM STREQUAL "arm")
  set(CMAKE_C_COMPILER "aarch64-linux-gnu-gcc")
  set(CMAKE_CXX_COMPILER "aarch64-linux-gnu-g++") 
endif()

# 查找依赖包
find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)
find_package(std_msgs REQUIRED)
find_package(drdds REQUIRED)
# 状态机、输入接口和策略推理由 s10_control_core 编译，它与 drdds 同时构建
find_package(s10_control_core REQUIRED)

set(THIRD_PARTY ${CMAKE_CURRENT_SOURCE_DIR}/third_party)

include_directories(
  include/types
  include/utils
  interface/robot
  interface/user_command
  interface/network
  state_machine
  run_policy
  ${THIRD_PARTY}/eigen/
  ${THIRD_PARTY}/gamepad/include
  ${THIRD_PARTY}/onnxruntime/${BUILD_PLATFORM}/include
)

# 子目录
add_subdirectory(interface)

# 运行时路径设置
set(CMAKE_EXE_LINKER_FLAGS "-Wl,--disable-new-dtags")
set(CMAKE_BUILD_WITH_INSTALL_RPATH TRUE)
set(CMAKE_INSTALL_RPATH_USE_LINK_PATH TRUE)


set(CMAKE_INSTALL_RPATH 
  ${THIRD_PARTY}/onnxruntime/${BUILD_PLATFORM}/lib/
  ../lib/onnxruntime/
)

# 这里只编译依赖 drdds 消息的部分：DDS 接口和装配状态机的入口。
# 头文件只保留声明，各文件可以并行编译；每个话题的 rclcpp 端点各占一个翻译单元
# （见 interface/robot/hardware/dds_endpoints.hpp）。
# rclcpp 和 Eigen 只解析一次：预编译头在编译这些文件之前生成
add_library(s10_dds_interfaces STATIC
  src/dds_interface.cpp
  src/s10_interface.cpp
  src/dds_command_interface.cpp
  src/dds_endpoint_joints_cmd.cpp
  src/dds_endpoint_joints_data.cpp
  src/dds_endpoint_imu_data.cpp
  src/dds_endpoint_battery_data.cpp
  src/dds_endpoint_steer.cpp
  src/dds_endpoint_gamepad_key.cpp
  src/qw_state_machine.cpp
)

ament_target_dependencies(s10_dds_interfaces
  rclcpp
  std_msgs
  drdds
  s10_control_core
)

if(S10_PCH AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.16)
  target_precompile_headers(s10_dds_interfaces PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/cmake/s10_pch.hpp"
  )
endif()

# 策略 kp / kd 默认值放在独立的翻译单元和库里：调参时只需重编这一个文件再重新链接
add_library(s10_policy_gains STATIC
  run_policy/s10_policy_gains.cpp
)

add_executable(rl_deploy
  main.cpp
)

add_library(onnxruntime SHARED IMPORTED)
set_target_properties(onnxruntime PROPERTIES IMPORTED_LOCATION "${THIRD_PARTY}/onnxruntime//${BUILD_PLATFORM}/lib/libonnxruntime.so")

# rclcpp、std_msgs、drdds 和 s10_control_core 由 s10_dds_interfaces 带给 rl_deploy
if(BUILD_PLATFORM STREQUAL "arm")
  target_link_libraries(rl_deploy
    s10_dds_interfaces
    s10_policy_gains
    interface
    onnxruntime
    -lpthread
    -lm
    -lrt
    -ldl
    -lstdc++
  )
else()
  target_link_libraries(rl_deploy
    s10_dds_interfaces
    s10_policy_gains
    interface
    onnxruntime
    -lpthread
    -lm
    -lrt
    -ldl
    -lstdc++
  )
endif()


install(TARGETS rl_deploy
  DESTINATION lib/${PROJECT_NAME}
)

ament_package()
