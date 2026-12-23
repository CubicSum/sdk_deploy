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

if(BUILD_PLATFORM STREQUAL "arm")
  set(CMAKE_C_COMPILER "aarch64-linux-gnu-gcc")
  set(CMAKE_CXX_COMPILER "aarch64-linux-gnu-g++") 
endif()

# With -DS10_BIG_CORES=AUTO (or a list of CPUs for taskset) the compilers of
# this package run on the big cores of the onboard computer only; off by
# default. It must come before the targets are defined.
include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/s10_compile_settings.cmake")
s10_compiles_on_big_cores()

# 查找依赖包
find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)
find_package(std_msgs REQUIRED)
find_package(s10_control_core REQUIRED)
find_package(drdds REQUIRED)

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

# 子目录 interface/（手柄 SDK 和用户指令）由包 s10_control_core 编译，见 ../s10_control_core：
# 它不依赖 drdds，colcon 让它和 drdds 同时构建，不必等到最后这个包的回合。
# 这里的包含路径不变：入口和接口层的头文件都在这些目录里。

# 运行时路径设置
set(CMAKE_EXE_LINKER_FLAGS "-Wl,--disable-new-dtags")
set(CMAKE_BUILD_WITH_INSTALL_RPATH TRUE)
set(CMAKE_INSTALL_RPATH_USE_LINK_PATH TRUE)


set(CMAKE_INSTALL_RPATH 
  ${THIRD_PARTY}/onnxruntime/${BUILD_PLATFORM}/lib/
  ../lib/onnxruntime/
)

# rl_deploy 用到的两个库：
# - 控制核心 s10_control_core（状态机、输入和策略）由包 s10_control_core 编译，见 ../s10_control_core；
# - DDS 接口层 s10_dds_interfaces 通常由 drdds 包编译（../drdds/cmake/s10_dds_interfaces.cmake）：
#   它只用到 drdds 生成的头文件，所以能和生成的代码同时编译。
# 安装的 drdds 不带这一层时（例如上游的 drdds，或 -DDRDDS_WITH_S10_INTERFACES=OFF），在这里编译。
set(_dds_interfaces "")
if(TARGET drdds::s10_dds_interfaces)
  set(_dds_interfaces drdds::s10_dds_interfaces)
elseif(DEFINED drdds_TARGETS)
  foreach(_target IN LISTS drdds_TARGETS)
    if(_target STREQUAL "s10_dds_interfaces" OR _target MATCHES "::s10_dds_interfaces$")
      set(_dds_interfaces "${_target}")
    endif()
  endforeach()
endif()
if(_dds_interfaces STREQUAL "")
  message(STATUS "s10_sdk_deploy: the DDS interface layer is compiled here; the drdds package does not provide it")
  set(S10_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
  include("${CMAKE_CURRENT_SOURCE_DIR}/../drdds/cmake/s10_dds_interfaces.cmake")
  set(_dds_interfaces s10_dds_interfaces)
else()
  message(STATUS "s10_sdk_deploy: the DDS interface layer comes from the drdds package (${_dds_interfaces})")
endif()
set(_control_core s10_control_core::s10_control_core)
# interface 库也由包 s10_control_core 导出
if(NOT TARGET s10_control_core::interface)
  message(FATAL_ERROR "s10_sdk_deploy: the package s10_control_core does not provide the library interface")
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
# s10_dds_interfaces 用到 s10_control_core；s10_control_core 用到 s10_policy_gains 和 onnxruntime。
# 两个库都作为 rl_deploy 的直接链接项：CMake 把直接静态库的依赖排在 rl_deploy 的直接项之后，
# 那样 s10_control_core 会落到 s10_policy_gains 的后面
target_link_libraries(rl_deploy
  ${_dds_interfaces}
  ${_control_core}
)
# rclcpp、std_msgs 和 drdds 生成的库
ament_target_dependencies(rl_deploy
  rclcpp
  std_msgs
  drdds
)
target_link_libraries(rl_deploy
  s10_policy_gains
  s10_control_core::interface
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
