# Waits for the precompiled header of rclcpp that the package s10_control_core
# builds while drdds is being configured, in case it is not finished when the
# files of the DDS interface layer are ready to compile: at most
# S10_DDS_PCH_WAIT seconds. Run by a build rule of drdds (see
# ../drdds/cmake/s10_dds_interfaces.cmake) with
#   cmake -DS10_DDS_PCH_DIR=<directory of the header> -DS10_DDS_PCH_FILE=<file>
#         -DS10_DDS_PCH_WAIT=<seconds> -DS10_DDS_PCH_STAMP=<stamp>
#         -DS10_DDS_PCH_DEPFILE=<dependency file> -P wait_for_pch.cmake
#
# The rule writes the stamp, and when the header is there a dependency file
# that names it, so that the stamp is made again when the header is.

if(NOT DEFINED S10_DDS_PCH_DIR OR NOT DEFINED S10_DDS_PCH_FILE
   OR NOT DEFINED S10_DDS_PCH_WAIT OR NOT DEFINED S10_DDS_PCH_STAMP
   OR NOT DEFINED S10_DDS_PCH_DEPFILE)
  message(FATAL_ERROR "wait_for_pch.cmake: S10_DDS_PCH_DIR, S10_DDS_PCH_FILE, S10_DDS_PCH_WAIT, S10_DDS_PCH_STAMP and S10_DDS_PCH_DEPFILE must be set")
endif()

set(_waited 0)
if(IS_DIRECTORY "${S10_DDS_PCH_DIR}" AND NOT EXISTS "${S10_DDS_PCH_FILE}")
  # four sleeps of a quarter of a second for every second: each sleep is a
  # process, and starting one is what is slow on the S10
  math(EXPR _quarters "${S10_DDS_PCH_WAIT} * 4")
  while(_waited LESS _quarters AND NOT EXISTS "${S10_DDS_PCH_FILE}")
    execute_process(COMMAND "${CMAKE_COMMAND}" -E sleep 0.25 RESULT_VARIABLE _result)
    if(NOT _result EQUAL 0)
      # this CMake cannot sleep a fraction of a second: one whole one then
      execute_process(COMMAND "${CMAKE_COMMAND}" -E sleep 1 RESULT_VARIABLE _result)
      math(EXPR _waited "${_waited} + 4")
    else()
      math(EXPR _waited "${_waited} + 1")
    endif()
  endwhile()
endif()

if(EXISTS "${S10_DDS_PCH_FILE}")
  file(WRITE "${S10_DDS_PCH_DEPFILE}" "${S10_DDS_PCH_STAMP}: ${S10_DDS_PCH_FILE}\n")
else()
  file(WRITE "${S10_DDS_PCH_DEPFILE}" "")
endif()
file(TOUCH "${S10_DDS_PCH_STAMP}")
