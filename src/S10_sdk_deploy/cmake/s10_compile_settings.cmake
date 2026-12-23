#
# How the C++ code of the S10 SDK is compiled when a package of this repository
# compiles it into libraries. Two packages do that, each with its own module:
#
#   s10_control_core    src/s10_control_core/cmake/s10_control_core.cmake
#                       the state machine, the inputs and the policy: no drdds
#   drdds               src/drdds/cmake/s10_dds_interfaces.cmake
#                       the rclcpp endpoints and the DDS interface layer
#
# S10_SDK_DIR must name the S10 SDK directory before this file is included
# (s10_library_compile_settings() uses it). The third thing here,
# s10_target_on_big_cores(), needs nothing but the target.

include_guard()

set(BUILD_PLATFORM "x86" CACHE STRING "Target platform (x86 or arm)")

# Which CPUs the longest files of the build are compiled on. The onboard
# computer of the S10 has four big and four little cores (RK3588: A76 and
# A55), and with the official command make runs eight jobs at a time, so a
# long file can land on a little core and take two to three times as long.
# With S10_BIG_CORES the DDS interface layer, whose files with an rclcpp
# endpoint are the longest of the build, is compiled on the big cores only
# (s10_target_on_big_cores() below, called by
# ../drdds/cmake/s10_dds_interfaces.cmake). Nothing else is held to them:
# eight jobs on four cores made the build 70 % longer on the bench when the
# compilers were held to half of its four equal cores, so the rest runs where
# the scheduler puts it.
#   AUTO   the CPUs with the highest capacity under /sys/devices/system/cpu,
#          when they are not all of them; nothing on a homogeneous machine
#   a list for taskset, for example "4-7"
#   OFF    (the default): every CPU, as before. An experiment: the bench on
#          equal cores cannot tell the two apart, robot_matrix.sh can.
set(S10_BIG_CORES "OFF" CACHE STRING
  "CPUs the DDS interface layer is compiled on: OFF, AUTO, or a list for taskset (for example 4-7)")

# s10_big_core_launcher(<variable>): taskset with its arguments when the big
# cores are known, else nothing, in the variable of the caller
function(s10_big_core_launcher out)
  set("${out}" "" PARENT_SCOPE)
  if(NOT S10_BIG_CORES OR S10_BIG_CORES STREQUAL "OFF" OR S10_BIG_CORES STREQUAL "off")
    return()
  endif()
  set(_cpus "")
  if(S10_BIG_CORES STREQUAL "AUTO" OR S10_BIG_CORES STREQUAL "auto" OR S10_BIG_CORES STREQUAL "ON")
    # the kernel gives every CPU a capacity; on a big.LITTLE SoC the big ones
    # have the highest (S10_SYSFS_CPU names where the kernel describes them:
    # for a test with a copy of that directory)
    if(NOT S10_SYSFS_CPU)
      set(S10_SYSFS_CPU "/sys/devices/system/cpu")
    endif()
    set(_big "")
    set(_max 0)
    file(GLOB _capacity_files "${S10_SYSFS_CPU}/cpu[0-9]*/cpu_capacity")
    foreach(_file IN LISTS _capacity_files)
      file(READ "${_file}" _capacity)
      string(STRIP "${_capacity}" _capacity)
      if(_capacity GREATER _max)
        set(_max "${_capacity}")
      endif()
    endforeach()
    foreach(_file IN LISTS _capacity_files)
      file(READ "${_file}" _capacity)
      string(STRIP "${_capacity}" _capacity)
      if(_capacity EQUAL _max)
        get_filename_component(_cpu "${_file}" DIRECTORY)
        string(REGEX REPLACE ".*cpu([0-9]+)$" "\\1" _number "${_cpu}")
        list(APPEND _big "${_number}")
      endif()
    endforeach()
    list(LENGTH _capacity_files _count)
    list(LENGTH _big _big_count)
    if(_big_count GREATER 0 AND NOT _big_count EQUAL _count)
      if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.18)
        list(SORT _big COMPARE NATURAL ORDER ASCENDING)
      else()
        list(SORT _big)
      endif()
      list(JOIN _big "," _cpus)
    endif()
  else()
    set(_cpus "${S10_BIG_CORES}")
  endif()
  if(NOT _cpus)
    return()
  endif()
  find_program(_taskset NAMES taskset)
  if(NOT _taskset)
    message(STATUS "${PROJECT_NAME}: taskset not found: the DDS interface layer is compiled on every CPU")
    return()
  endif()
  message(STATUS "${PROJECT_NAME}: the DDS interface layer is compiled on CPU ${_cpus} (-DS10_BIG_CORES=OFF: on every CPU)")
  set("${out}" "${_taskset}" -c "${_cpus}" PARENT_SCOPE)
endfunction()

# The compilers and the linker of one target run on the big cores. A
# launcher the target already has (the timing wrapper of the bench) stays,
# after taskset.
function(s10_target_on_big_cores target)
  s10_big_core_launcher(_launcher)
  if(NOT _launcher)
    return()
  endif()
  foreach(_language C CXX)
    get_target_property(_launcher_before ${target} ${_language}_COMPILER_LAUNCHER)
    if(NOT _launcher_before OR _launcher_before STREQUAL "_launcher_before-NOTFOUND")
      set(_launcher_before "")
    endif()
    set_property(TARGET ${target} PROPERTY ${_language}_COMPILER_LAUNCHER ${_launcher} ${_launcher_before})
  endforeach()
endfunction()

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
