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
  ${CMAKE_CURRENT_SOURCE_DIR}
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

# rl_deploy 的 DDS 接口层（rclcpp 端点、状态机的装配和运行）由 drdds 包编译：它只用到 drdds
# 生成的头文件，所以能和 drdds 自己的库同时编译，见 ../drdds/cmake/s10_dds_interfaces.cmake。
# 安装的 drdds 不带这一层时（例如上游的 drdds），在这里编译：头文件只保留声明，各文件并行编译，
# 每个话题的 rclcpp 端点各占一个翻译单元（见 interface/robot/hardware/dds_endpoints.hpp）。
set(_dds_interfaces "")
if(DEFINED drdds_TARGETS)
  foreach(_target IN LISTS drdds_TARGETS)
    if(_target STREQUAL "s10_dds_interfaces" OR _target MATCHES "::s10_dds_interfaces$")
      set(_dds_interfaces "${_target}")
    endif()
  endforeach()
endif()
if(_dds_interfaces STREQUAL "")
  message(STATUS "s10_sdk_deploy: the DDS interface layer is compiled here; the drdds package does not provide it")
  add_library(s10_dds_interfaces STATIC
    src/s10_deploy.cpp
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

  # Eigen 和 rclcpp 只解析一次：预编译头 cmake/s10_pch.hpp 在编译这些文件之前生成
  if(S10_PCH AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.16)
    target_precompile_headers(s10_dds_interfaces PRIVATE
      "${CMAKE_CURRENT_SOURCE_DIR}/cmake/s10_pch.hpp"
    )
  endif()
  set(_dds_interfaces s10_dds_interfaces)
else()
  message(STATUS "s10_sdk_deploy: the DDS interface layer comes from the drdds package (${_dds_interfaces})")
endif()

# 策略 kp / kd 默认值放在独立的翻译单元和库里：调参时只需重编这一个文件再重新链接
add_library(s10_policy_gains STATIC
  run_policy/s10_policy_gains.cpp
)

# 入口只有 main()：状态机在库里创建和运行（src/s10_deploy.cpp），这个文件不用解析 rclcpp
add_executable(rl_deploy
  main.cpp
)

add_library(onnxruntime SHARED IMPORTED)
set_target_properties(onnxruntime PROPERTIES IMPORTED_LOCATION "${THIRD_PARTY}/onnxruntime//${BUILD_PLATFORM}/lib/libonnxruntime.so")

# 链接顺序：GNU ld 从左到右解析静态库，依赖别人的静态库在前，被依赖的在后，共享库最后。
# s10_dds_interfaces 用到 s10_control_core；s10_control_core 用到 s10_policy_gains 和 onnxruntime
target_link_libraries(rl_deploy
  ${_dds_interfaces}
)
if(DEFINED s10_control_core_TARGETS)
  target_link_libraries(rl_deploy ${s10_control_core_TARGETS})
else()
  ament_target_dependencies(rl_deploy s10_control_core)
endif()
# rclcpp、std_msgs 和 drdds 生成的库
ament_target_dependencies(rl_deploy
  rclcpp
  std_msgs
  drdds
)
target_link_libraries(rl_deploy
  s10_policy_gains
  interface
  onnxruntime
  -lpthread
  -lm
  -lrt
  -ldl
  -lstdc++
)


install(TARGETS rl_deploy
  DESTINATION lib/${PROJECT_NAME}
)

ament_package()
