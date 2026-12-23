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
# The generator modules repeat two lookups when rosidl_generate_interfaces()
# loads them, the Python interpreter and the IDL files of the packages the
# interfaces depend on; from here on they get the first result of each. See
# the file. -DROSIDL_LOOKUPS_ONCE=OFF makes every lookup again, as before.
option(ROSIDL_LOOKUPS_ONCE "Answer the repeated lookups of the configure run from their first results" ON)
if(ROSIDL_LOOKUPS_ONCE)
  include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/lookups_once.cmake")
endif()
find_package(geometry_msgs REQUIRED)
find_package(std_msgs REQUIRED)
find_package(sensor_msgs REQUIRED)

file(GLOB_RECURSE MSG_FILES RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}/msg" "msg/*.msg")
list(TRANSFORM MSG_FILES PREPEND "msg/")

file(GLOB_RECURSE SRV_FILES RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}/srv" "srv/*.srv")
list(TRANSFORM SRV_FILES PREPEND "srv/")

# The rosidl generators run in one process tree instead of one process each:
# the IDL files are parsed once and the generators share that work, see
# cmake/rosidl_batch.cmake. -DROSIDL_BATCH=OFF runs them as before. The C++
# headers of the interfaces are generated while this configures; every other
# generator runs by its build rule.
include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/rosidl_batch.cmake")
rosidl_batch_begin()
rosidl_generate_interfaces(${PROJECT_NAME}
  ${MSG_FILES}
  ${SRV_FILES}
  DEPENDENCIES geometry_msgs std_msgs sensor_msgs
)
rosidl_batch_end()

# S10 SDK 的 DDS 接口层在这里编译，见 cmake/s10_dds_interfaces.cmake：
# - 它只用到 drdds 生成的 C++ 头文件，配置阶段已经生成，make 一开始就能编译，
#   与其余生成器的产物（构建期生成）和生成的代码的编译同时进行；
# - 它的目标在 rosidl 的目标之后创建：make 按这个顺序起任务，核少的时候先起生成，
#   不会让生成等到这一层最长的文件编完。
# 控制核心（状态机、输入和策略）不依赖 drdds，由包 s10_control_core 编译，
# colcon 让它和 drdds 同时构建；s10_sdk_deploy 包只保留入口 main() 和链接。
# -DDRDDS_WITH_S10_INTERFACES=OFF 时不在这里编译，s10_sdk_deploy 会自己编译这一层。
option(DRDDS_WITH_S10_INTERFACES "Compile the DDS interface layer of the S10 SDK together with the drdds libraries" ON)
if(DRDDS_WITH_S10_INTERFACES AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/../S10_sdk_deploy/src/dds_interface.cpp")
  set(S10_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../S10_sdk_deploy")
  set(S10_INTERFACES_WITH_GENERATED_HEADERS ON)
  include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/s10_dds_interfaces.cmake")
  install(TARGETS s10_dds_interfaces
    EXPORT export_s10_dds_interfaces
    ARCHIVE DESTINATION lib)
  # 必须在本文件的作用域里调用：这两个宏把要导出的东西记在所在作用域的变量里
  ament_export_targets(export_s10_dds_interfaces HAS_LIBRARY_TARGET)
  ament_export_dependencies(rclcpp std_msgs)
endif()

if(TARGET s10_dds_interfaces)
  s10_dds_interfaces_wait_for_headers()
endif()

# 生成的代码：同一个库的若干个文件放在一个翻译单元里编译，公共的头文件只解析一次。
# 每个翻译单元的固定开销（启动编译器、解析 rosidl 和 Fast-CDR 的头文件）占这些文件
# 编译时间的大半，所以是 CPU 最多的那部分；真机上启动进程又是最慢的一类操作。
# introspection_cpp 能合并，但要先按类型的依赖排序，见 cmake/type_order.cmake。
# C 生成器库的 *__description.c 里有同名的 static 数组，合并前要把每个文件的数组
# 改名，见 cmake/c_generator_one_unit.cmake。
# 每批不大：翻译单元越长，落在较慢的核上的那一批越拖尾。Fast-CDR 的两个库按
# DRDDS_UNITY_BATCH_SIZE 分批，另外三个库整库一批（都不超过一秒）。
option(DRDDS_UNITY_BUILD "Compile the generated code of drdds in batches" ON)
set(DRDDS_UNITY_BATCH_SIZE "7" CACHE STRING "Generated C++ files per translation unit of the Fast-CDR type support")
if(DRDDS_UNITY_BUILD AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.16)
  foreach(_library
      ${PROJECT_NAME}__rosidl_typesupport_fastrtps_c
      ${PROJECT_NAME}__rosidl_typesupport_fastrtps_cpp)
    if(TARGET ${_library})
      set_property(TARGET ${_library} PROPERTY UNITY_BUILD TRUE)
      set_property(TARGET ${_library} PROPERTY UNITY_BUILD_BATCH_SIZE ${DRDDS_UNITY_BATCH_SIZE})
    endif()
  endforeach()
  foreach(_library
      ${PROJECT_NAME}__rosidl_typesupport_cpp
      ${PROJECT_NAME}__rosidl_typesupport_c
      ${PROJECT_NAME}__rosidl_typesupport_introspection_c)
    if(TARGET ${_library})
      set_property(TARGET ${_library} PROPERTY UNITY_BUILD TRUE)
      set_property(TARGET ${_library} PROPERTY UNITY_BUILD_BATCH_SIZE 64)
    endif()
  endforeach()
  if(TARGET ${PROJECT_NAME}__rosidl_typesupport_introspection_cpp)
    include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/type_order.cmake")
    drdds_introspection_one_unit(${PROJECT_NAME}__rosidl_typesupport_introspection_cpp
      ${PROJECT_NAME} "${CMAKE_CURRENT_SOURCE_DIR}")
  endif()
  # C 生成器库：函数、类型支持各一个单元，类型描述一个单元（cmake/c_generator_one_unit.cmake）；
  # Python 扩展的 C 支持库整库一个单元
  include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/c_generator_one_unit.cmake")
  drdds_c_generator_one_unit(${PROJECT_NAME}__rosidl_generator_c)
  if(TARGET ${PROJECT_NAME}__rosidl_generator_py)
    set_property(TARGET ${PROJECT_NAME}__rosidl_generator_py PROPERTY UNITY_BUILD TRUE)
    set_property(TARGET ${PROJECT_NAME}__rosidl_generator_py PROPERTY UNITY_BUILD_BATCH_SIZE 64)
  endif()
endif()

ament_export_dependencies(rosidl_default_runtime)
ament_package()

