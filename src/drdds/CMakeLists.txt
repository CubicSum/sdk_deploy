cmake_minimum_required(VERSION 3.5)
project(drdds)

# Default to C99
if(NOT CMAKE_C_STANDARD)
  set(CMAKE_C_STANDARD 99)
endif()

# Default to C++14
if(NOT CMAKE_CXX_STANDARD)
  set(CMAKE_CXX_STANDARD 14)
endif()

if(CMAKE_COMPILER_IS_GNUCXX OR CMAKE_CXX_COMPILER_ID MATCHES "Clang")
  add_compile_options(-Wall -Wextra -Wpedantic)
endif()

if(POLICY CMP0148)
  cmake_policy(SET CMP0148 OLD)
endif()

find_package(ament_cmake REQUIRED)
find_package(rosidl_default_generators REQUIRED)
find_package(geometry_msgs REQUIRED)
find_package(std_msgs REQUIRED)
find_package(sensor_msgs REQUIRED)

file(GLOB_RECURSE MSG_FILES RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}/msg" "msg/*.msg")
list(TRANSFORM MSG_FILES PREPEND "msg/")

file(GLOB_RECURSE SRV_FILES RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}/srv" "srv/*.srv")
list(TRANSFORM SRV_FILES PREPEND "srv/")

# S10 SDK 的 C++ 代码在这里编译，见 cmake/s10_libraries.cmake：
# - DDS 接口层只用到 drdds 生成的头文件，头文件一生成就开始编译，与生成的代码同时进行；
# - 控制核心不依赖 drdds，和 DDS 接口层共用一个预编译头，所以放在同一个 CMake 工程里；
# - 这些目标先于 rosidl 的目标创建，生成结束后最先调度的是其中最耗时的文件。
# s10_sdk_deploy 包只保留入口 main() 和链接。
# -DDRDDS_WITH_S10_LIBRARIES=OFF 时不在这里编译，s10_sdk_deploy 会自己编译这两个库。
option(DRDDS_WITH_S10_LIBRARIES "Compile the C++ code of the S10 SDK together with the drdds libraries" ON)
if(DRDDS_WITH_S10_LIBRARIES AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/../S10_sdk_deploy/src/dds_interface.cpp")
  set(S10_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../S10_sdk_deploy")
  set(S10_LIBRARIES_WITH_GENERATED_HEADERS ON)
  include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/s10_libraries.cmake")
  install(TARGETS s10_pch s10_control_core s10_dds_interfaces
    EXPORT export_s10_libraries
    ARCHIVE DESTINATION lib)
  # 必须在本文件的作用域里调用：这两个宏把要导出的东西记在所在作用域的变量里
  ament_export_targets(export_s10_libraries HAS_LIBRARY_TARGET)
  ament_export_dependencies(rclcpp std_msgs)
endif()

# The rosidl generators run in one process tree instead of one process each:
# the IDL files are parsed once and the generators share that work, see
# cmake/rosidl_batch.cmake. -DROSIDL_BATCH=OFF runs them as before.
include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/rosidl_batch.cmake")
rosidl_batch_begin()
rosidl_generate_interfaces(${PROJECT_NAME}
  ${MSG_FILES}
  ${SRV_FILES}
  DEPENDENCIES geometry_msgs std_msgs sensor_msgs
)
rosidl_batch_end()

if(TARGET s10_dds_interfaces)
  s10_libraries_wait_for_headers()
endif()

ament_export_dependencies(rosidl_default_runtime)
ament_package()

