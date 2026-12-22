# Copyright 2026 DeepRobotics
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

#
# Run the rosidl generators of one interface package in one process tree.
#
# The stock build starts a Python interpreter for every generator, and each of
# them imports its modules and parses every IDL file again. With this module
# the generator commands that the generators' own CMake code registers are
# collected and replaced by a single command that runs rosidl_batch.py. That
# script parses the IDL files once and runs the unmodified generator scripts
# with the arguments they were given, in forked workers that share the parsed
# files. Every generator runs; nothing is generated differently.
#
# Usage, in the package that defines the interfaces:
#   include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/rosidl_batch.cmake")
#   rosidl_batch_begin()
#   rosidl_generate_interfaces(${PROJECT_NAME} ...)
#   rosidl_batch_end()
#
# rosidl_batch_end() also runs the generators right away, while CMake
# configures (ROSIDL_BATCH_AT_CONFIGURE, default ON), so that the build does
# not start with them; when no interface file changed the script finds every
# output up to date and exits. And it adds the target <package>_generated with
# everything the generators produce: code that only needs the headers can
# depend on it and compile while the libraries are being built.
#
# -DROSIDL_BATCH=OFF leaves the generator commands exactly as the stock build
# registers them. The same happens on a system where the script does not pass
# its self test: the commands are then registered where and how rosidl does it.

option(ROSIDL_BATCH "Run the rosidl generators of this package in one process" ON)
option(ROSIDL_BATCH_AT_CONFIGURE
  "Run the generators while CMake configures the package, not first when it is built" ON)
set(ROSIDL_BATCH_JOBS "" CACHE STRING
  "Generators rosidl_batch runs at the same time (default: as many as there are)")
set(ROSIDL_BATCH_DEPENDENT_TARGETS "" CACHE STRING
  "Targets in another directory that use the generated files (rosidl_generator_py's are known)")

set(_rosidl_batch_collecting FALSE)
set(_rosidl_batch_usable FALSE)
set(_rosidl_batch_dir "")
set(_rosidl_batch_source_dir "")
set(_rosidl_batch_package "")

# Escape a value for a JSON string.
function(_rosidl_batch_json_string out value)
  set(_v "${value}")
  string(REPLACE "\\" "\\\\" _v "${_v}")
  string(REPLACE "\"" "\\\"" _v "${_v}")
  set(${out} "\"${_v}\"" PARENT_SCOPE)
endfunction()

# Remember one generator invocation for rosidl_batch_end(). The state lives in
# global properties and files because rosidl_generator_py registers its command
# from a subdirectory scope.
function(_rosidl_batch_record script outputs argv_json comment)
  get_property(_count GLOBAL PROPERTY ROSIDL_BATCH_COUNT)
  math(EXPR _count "${_count} + 1")
  set_property(GLOBAL PROPERTY ROSIDL_BATCH_COUNT "${_count}")

  get_filename_component(_name "${script}" NAME)
  _rosidl_batch_json_string(_j_script "${script}")
  _rosidl_batch_json_string(_j_comment "${comment}")
  _rosidl_batch_json_string(_j_dir "${CMAKE_CURRENT_BINARY_DIR}")
  # the files the generator produces, so that the batch can tell whether
  # they are up to date when it runs while CMake configures
  set(_j_outputs "")
  foreach(_output IN LISTS outputs)
    if(NOT _j_outputs STREQUAL "")
      string(APPEND _j_outputs ",")
    endif()
    _rosidl_batch_json_string(_j_output "${_output}")
    string(APPEND _j_outputs "${_j_output}")
  endforeach()
  set(_commands "${_rosidl_batch_dir}/rosidl_batch__commands.json")
  if(_count EQUAL 1)
    file(WRITE "${_commands}" "[\n")
  else()
    file(APPEND "${_commands}" ",\n")
  endif()
  file(APPEND "${_commands}" "{\"script\": ${_j_script}, \"args\": [${argv_json}], \"comment\": ${_j_comment}, \"directory\": ${_j_dir}, \"outputs\": [${_j_outputs}]}")

  set_property(GLOBAL APPEND PROPERTY ROSIDL_BATCH_OUTPUTS "${outputs}")
  set_property(GLOBAL APPEND PROPERTY ROSIDL_BATCH_DEPENDS "${script}")
  if(_name STREQUAL "rosidl_generator_cpp")
    # the C++ headers of the interfaces: what a consumer needs before it can
    # compile against them
    set_property(GLOBAL APPEND PROPERTY ROSIDL_BATCH_CPP_OUTPUTS "${outputs}")
  endif()
  if(NOT CMAKE_CURRENT_SOURCE_DIR STREQUAL _rosidl_batch_source_dir)
    # the targets that use these files live in another directory and cannot
    # see the rule of the single command, which is added in the package's own
    # directory; they get a target-level dependency in rosidl_batch_end()
    set_property(GLOBAL APPEND PROPERTY ROSIDL_BATCH_OTHER_DIRS "${CMAKE_CURRENT_SOURCE_DIR}")
  endif()
endfunction()

# Shadow add_custom_command() for this directory scope (and the scopes it adds
# later, e.g. the one rosidl_generator_py uses). While rosidl_batch collects, an
# OUTPUT command that runs a rosidl generator script with Python is recorded
# instead of being added; every other command goes to the built-in command
# with its arguments unchanged.
function(add_custom_command)
  set(_recorded FALSE)
  if(_rosidl_batch_collecting AND ARGC GREATER 0)
    # OUTPUT <files> COMMAND <program> [ARGS] <script> <args> DEPENDS <deps> COMMENT <text> VERBATIM
    # rosidl_generator_type_description writes COMMAND ... before OUTPUT <files>
    math(EXPR _last "${ARGC} - 1")
    set(_state "")
    set(_outputs "")
    set(_argv_json "")
    set(_script "")
    set(_comment "")
    set(_expect_program FALSE)
    set(_awaiting_script FALSE)
    set(_plain TRUE)
    foreach(_i RANGE 0 ${_last})
      set(_a "${ARGV${_i}}")
      if(_a STREQUAL "COMMAND")
        if(_script STREQUAL "")
          set(_state "argv")
          set(_expect_program TRUE)
          set(_awaiting_script FALSE)
        else()
          set(_plain FALSE)  # a second command: a form the batch does not handle
          break()
        endif()
      elseif(_a STREQUAL "ARGS" AND _state STREQUAL "argv" AND _awaiting_script)
        # legacy keyword between the program and its first argument
      elseif(_a STREQUAL "OUTPUT")
        if(_state STREQUAL "" OR _state STREQUAL "argv")
          set(_state "outputs")
        else()
          set(_plain FALSE)  # a form the batch does not handle
          break()
        endif()
      elseif(_a STREQUAL "DEPENDS")
        set(_state "depends")
      elseif(_a STREQUAL "COMMENT")
        set(_state "comment")
      elseif(_a STREQUAL "VERBATIM" OR _a STREQUAL "USES_TERMINAL" OR _a STREQUAL "APPEND")
        set(_state "")
      elseif(_a STREQUAL "WORKING_DIRECTORY" OR _a STREQUAL "MAIN_DEPENDENCY"
          OR _a STREQUAL "DEPFILE" OR _a STREQUAL "JOB_POOL")
        set(_plain FALSE)  # a form the batch does not handle
        break()
      elseif(_state STREQUAL "outputs")
        list(APPEND _outputs "${_a}")
      elseif(_state STREQUAL "argv")
        if(_expect_program)
          set(_expect_program FALSE)
          set(_awaiting_script TRUE)
          if(NOT _a STREQUAL "Python3::Interpreter")
            set(_plain FALSE)
            break()
          endif()
        elseif(_script STREQUAL "")
          set(_script "${_a}")
        else()
          if(NOT _argv_json STREQUAL "")
            string(APPEND _argv_json ",")
          endif()
          _rosidl_batch_json_string(_j "${_a}")
          string(APPEND _argv_json "${_j}")
        endif()
      elseif(_state STREQUAL "depends")
        # only the files: a target of the stock command (the interface package's
        # own target) would make the single command depend on its own outputs
        if(EXISTS "${_a}")
          set_property(GLOBAL APPEND PROPERTY ROSIDL_BATCH_DEPENDS "${_a}")
        endif()
      elseif(_state STREQUAL "comment")
        set(_comment "${_a}")
      endif()
    endforeach()

    # the program of the command must be a rosidl generator script
    get_filename_component(_name "${_script}" NAME)
    if(_plain AND NOT _outputs STREQUAL "" AND NOT _script STREQUAL "" AND NOT _argv_json STREQUAL ""
        AND EXISTS "${_script}" AND _name MATCHES "^rosidl_(generator|typesupport)_")
      _rosidl_batch_record("${_script}" "${_outputs}" "${_argv_json}" "${_comment}")
      set(_recorded TRUE)
    endif()
  endif()

  if(NOT _recorded)
    # the built-in command with the arguments unchanged; a list is used, so an
    # argument containing ';' is escaped to stay in one piece
    set(_args "")
    if(ARGC GREATER 0)
      math(EXPR _last "${ARGC} - 1")
      foreach(_i RANGE 0 ${_last})
        set(_a "${ARGV${_i}}")
        string(REPLACE ";" "\\;" _a "${_a}")
        list(APPEND _args "${_a}")
      endforeach()
    endif()
    _add_custom_command(${_args})
  endif()
endfunction()

function(rosidl_batch_begin)
  set(_rosidl_batch_collecting FALSE PARENT_SCOPE)
  set(_rosidl_batch_usable FALSE PARENT_SCOPE)
  if(NOT ROSIDL_BATCH)
    return()
  endif()
  set(_rosidl_batch_dir "${CMAKE_CURRENT_BINARY_DIR}" PARENT_SCOPE)
  set(_rosidl_batch_source_dir "${CMAKE_CURRENT_SOURCE_DIR}" PARENT_SCOPE)
  set(_rosidl_batch_package "${PROJECT_NAME}" PARENT_SCOPE)
  set_property(GLOBAL PROPERTY ROSIDL_BATCH_COUNT 0)
  set_property(GLOBAL PROPERTY ROSIDL_BATCH_OUTPUTS "")
  set_property(GLOBAL PROPERTY ROSIDL_BATCH_CPP_OUTPUTS "")
  set_property(GLOBAL PROPERTY ROSIDL_BATCH_DEPENDS "")
  set_property(GLOBAL PROPERTY ROSIDL_BATCH_OTHER_DIRS "")

  # the batch script must be able to run the generators on this system, and
  # CMake must be able to order the targets of another directory after it
  set(_script "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/rosidl_batch.py")
  set(_usable FALSE)
  if(EXISTS "${_script}" AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.19)
    find_package(Python3 QUIET COMPONENTS Interpreter)
    if(Python3_EXECUTABLE)
      execute_process(
        COMMAND "${Python3_EXECUTABLE}" "${_script}" --self-test
        RESULT_VARIABLE _result
        OUTPUT_QUIET ERROR_QUIET)
      if(_result EQUAL 0)
        set(_usable TRUE)
      endif()
    endif()
  endif()
  if(_usable)
    set(_rosidl_batch_usable TRUE PARENT_SCOPE)
    set(_rosidl_batch_collecting TRUE PARENT_SCOPE)
  else()
    message(STATUS "${PROJECT_NAME}: rosidl_batch is not usable here, running the generators one by one")
  endif()
endfunction()

function(rosidl_batch_end)
  set(_rosidl_batch_collecting FALSE PARENT_SCOPE)
  if(NOT _rosidl_batch_usable)
    return()
  endif()
  set(_script "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/rosidl_batch.py")
  set(_commands "${_rosidl_batch_dir}/rosidl_batch__commands.json")
  get_property(_count GLOBAL PROPERTY ROSIDL_BATCH_COUNT)
  if(_count EQUAL 0)
    return()
  endif()

  file(APPEND "${_commands}" "\n]\n")
  get_property(_outputs GLOBAL PROPERTY ROSIDL_BATCH_OUTPUTS)
  get_property(_depends GLOBAL PROPERTY ROSIDL_BATCH_DEPENDS)
  list(REMOVE_DUPLICATES _depends)
  set(_jobs "")
  if(ROSIDL_BATCH_JOBS)
    set(_jobs --jobs "${ROSIDL_BATCH_JOBS}")
  endif()
  _add_custom_command(
    OUTPUT ${_outputs}
    COMMAND "Python3::Interpreter" "${_script}"
      --commands "${_commands}"
      --package "${_rosidl_batch_package}"
      ${_jobs}
    DEPENDS ${_depends} "${_script}"
    COMMENT "Generating the ROS interfaces of ${_rosidl_batch_package} (${_count} generators in one process)"
    VERBATIM)

  # Everything the generators produce, as a target: code that only needs the
  # headers can depend on it and compile while the libraries are being built.
  add_custom_target(${_rosidl_batch_package}_generated DEPENDS ${_outputs})

  # Every target of this directory that lists one of the files has its own copy
  # of the rule and would run the command itself: they all wait for the target
  # above instead, so that the generators run once.
  get_directory_property(_targets BUILDSYSTEM_TARGETS)
  foreach(_target IN LISTS _targets)
    if(NOT _target STREQUAL "${_rosidl_batch_package}_generated")
      get_target_property(_type ${_target} TYPE)
      if(NOT _type STREQUAL "INTERFACE_LIBRARY")
        add_dependencies(${_target} ${_rosidl_batch_package}_generated)
      endif()
    endif()
  endforeach()

  # The rule of the single command lives in this directory. A target in
  # another directory that lists one of the files as a source cannot use that
  # rule (rosidl_generator_py builds its library in a subdirectory): those
  # targets wait for the target above as well. They are named, not looked up:
  # the directory property BUILDSYSTEM_TARGETS of another directory does not
  # list its own targets here.
  get_property(_other_dirs GLOBAL PROPERTY ROSIDL_BATCH_OTHER_DIRS)
  if(_other_dirs)
    set(_in_other_dirs
      ${_rosidl_batch_package}__py
      ${_rosidl_batch_package}__rosidl_generator_py
      ${ROSIDL_BATCH_DEPENDENT_TARGETS})
    foreach(_target IN LISTS _in_other_dirs)
      if(TARGET ${_target})
        add_dependencies(${_target} ${_rosidl_batch_package}_generated)
      endif()
    endforeach()
  endif()

  # Run the generators now, while CMake configures. Nothing else happens at
  # that time, and the build would otherwise start with them: the files with
  # a rclcpp endpoint can begin as soon as the precompiled header exists
  # instead of after the generators. On a rebuild where no interface file
  # changed the script finds every output up to date and exits. The rule
  # above stays: it runs the generators again when an interface file changes
  # without CMake being run again.
  if(ROSIDL_BATCH_AT_CONFIGURE)
    set(_inputs "${_rosidl_batch_dir}/rosidl_batch__inputs.txt")
    list(JOIN _depends "\n" _inputs_text)
    file(WRITE "${_inputs}" "${_inputs_text}\n")
    execute_process(
      COMMAND "${Python3_EXECUTABLE}" "${_script}"
        --commands "${_commands}"
        --package "${_rosidl_batch_package}"
        ${_jobs}
        --inputs "${_inputs}"
      RESULT_VARIABLE _result
      OUTPUT_VARIABLE _output
      ERROR_VARIABLE _error)
    if(NOT _result EQUAL 0)
      message(WARNING
        "${_rosidl_batch_package}: the generators did not run while configuring; they run when the package is built:\n${_error}")
    else()
      string(STRIP "${_output}" _output)
      string(REGEX REPLACE "\n" "; " _output "${_output}")
      message(STATUS "${_rosidl_batch_package}: generated while configuring: ${_output}")
    endif()
  endif()

  message(STATUS "${_rosidl_batch_package}: rosidl_batch runs ${_count} generators in one process")
endfunction()
