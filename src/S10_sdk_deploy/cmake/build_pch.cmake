# Builds the precompiled header of rclcpp for the DDS interface layer of the S10
# SDK. Run by a build rule of the package s10_control_core (see
# ../s10_control_core/cmake/s10_control_core.cmake) with
#   cmake -DS10_DDS_PCH_COMPILER=<compiler> [-DS10_DDS_PCH_LAUNCHER=<launcher>]
#         -DS10_DDS_PCH_CXX_FLAGS=<options every compile of the SDK code gets>
#         -DS10_DDS_PCH_CONFIG_FLAGS=<options of the build type>
#         -DS10_DDS_PCH_DEFINES=<file> -DS10_DDS_PCH_PACKAGE=<package name>
#         -DS10_DDS_PCH_HEADER=<header> -DS10_DDS_PCH_FILE=<file>
#         -P build_pch.cmake
#
# The macros and the include paths are the ones rclcpp gives every target that
# links it, written by CMake when it generates the build (S10_DDS_PCH_DEFINES
# is that file); ROS_PACKAGE_NAME is the name of the package that compiles the
# layer: GCC uses a precompiled header only when every macro and every option
# of the compile is the one it was compiled with.
#
# The header is written under a temporary name and renamed at the end, so that
# a compile that finds it never gets it half-written.

foreach(_variable S10_DDS_PCH_COMPILER S10_DDS_PCH_CXX_FLAGS S10_DDS_PCH_CONFIG_FLAGS
                  S10_DDS_PCH_DEFINES S10_DDS_PCH_PACKAGE S10_DDS_PCH_HEADER S10_DDS_PCH_FILE)
  if(NOT DEFINED ${_variable})
    message(FATAL_ERROR "build_pch.cmake: ${_variable} must be set")
  endif()
endforeach()
include("${S10_DDS_PCH_DEFINES}")

set(_command "")
if(S10_DDS_PCH_LAUNCHER)
  set(_command "${S10_DDS_PCH_LAUNCHER}")
endif()
separate_arguments(_base_flags UNIX_COMMAND "${S10_DDS_PCH_CXX_FLAGS}")
separate_arguments(_config_flags UNIX_COMMAND "${S10_DDS_PCH_CONFIG_FLAGS}")
set(_define_flags "")
foreach(_definition IN LISTS S10_DDS_PCH_RCLCPP_DEFINITIONS)
  if(_definition MATCHES "^\\$<")
    # one that only the build system can evaluate: not known here
    continue()
  endif()
  list(APPEND _define_flags "-D${_definition}")
endforeach()
# ROS_PACKAGE_NAME, as the module that defines it for the package writes it on
# the command line of every file: the quotes are escaped
list(APPEND _define_flags "-DROS_PACKAGE_NAME=\\\"${S10_DDS_PCH_PACKAGE}\\\"")
set(_include_flags "")
foreach(_dir IN LISTS S10_DDS_PCH_RCLCPP_INCLUDE_DIRS)
  if(_dir MATCHES "^\\$<")
    continue()
  endif()
  list(APPEND _include_flags -isystem "${_dir}")
endforeach()

list(APPEND _command "${S10_DDS_PCH_COMPILER}" ${_base_flags} ${_config_flags}
     ${_define_flags} ${_include_flags} -std=gnu++17 -fPIC -w
     -x c++-header "${S10_DDS_PCH_HEADER}" -o "${S10_DDS_PCH_FILE}.tmp"
     -MD -MF "${S10_DDS_PCH_FILE}.d" -MT "${S10_DDS_PCH_FILE}")
execute_process(COMMAND ${_command} RESULT_VARIABLE _result)
if(NOT _result EQUAL 0)
  file(REMOVE "${S10_DDS_PCH_FILE}.tmp")
  message(FATAL_ERROR "build_pch.cmake: the compiler could not precompile ${S10_DDS_PCH_HEADER} (exit ${_result})")
endif()
execute_process(COMMAND "${CMAKE_COMMAND}" -E rename "${S10_DDS_PCH_FILE}.tmp" "${S10_DDS_PCH_FILE}"
  RESULT_VARIABLE _result)
if(NOT _result EQUAL 0)
  message(FATAL_ERROR "build_pch.cmake: could not rename ${S10_DDS_PCH_FILE}.tmp")
endif()
