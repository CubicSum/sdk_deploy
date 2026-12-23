#
# The lookups of the configure run are made once, not once per generator.
#
# While rosidl_generate_interfaces() loads the generator modules of rosidl,
# every module repeats the lookups the ones before it have already made. They
# do not depend on anything that changes while a package is being configured,
# so from the second time on they are answered from the first result.
#
# 1. The Python interpreter. Every module asks for it again:
#    find_package(Python3 REQUIRED COMPONENTS Interpreter), ten times for this
#    package. Every ask makes CMake start the interpreter several times, to
#    check that it runs and which version it is: about a hundred starts, one
#    after the other, taking more than a third of the time of configuring
#    this package on the arm64 runner of the bench, and more still where
#    starting a process takes longer, like on the onboard computer of the S10.
#
# 2. The IDL files of the packages the interfaces depend on. Every module asks
#    for the path of every one of them again (rosidl_find_package_idl()),
#    each time normalising the path part by part in CMake: about 470 calls
#    for this package, well over a second of the configure run.
#
# 3. The normalisation of a path. normalize_path() of ament_cmake_core walks
#    the path component by component in CMake; the generator modules call it
#    for every file of every interface, about 700 times for this package.
#    CMake 3.20 has the same normalisation built in (cmake_path(NORMAL_PATH)),
#    eight times faster. The built-in is used where it gives the same result;
#    for the shapes where it does not (a leading "./", a trailing slash, a
#    ".." above the root) the function of ament_cmake_core runs, which keeps
#    its name with a leading underscore.
#
# Include this file after find_package(rosidl_default_generators REQUIRED):
# ament_cmake has found the interpreter and loaded normalize_path(), and
# rosidl_cmake is loaded. Include it at the scope of the package's
# CMakeLists.txt; from there on, find_package(), rosidl_find_package_idl()
# and normalize_path() are the three below.
#
# Any other call goes to CMake's own command (a version, another component
# such as Development, any other package) or to the function of rosidl_cmake
# or of ament_cmake_core, which keep their names with a leading underscore.
# find_package() is a
# macro, not a function, so that what CMake's find_package() sets still lands
# in the scope of the caller, as it would without this file. In a macro the
# arguments exist only through ${...}: a bare ARGC or ARGV0 is an undefined
# variable to if(), and the condition would never hold.

macro(find_package)
  set(_answered FALSE)
  if("${ARGC}" EQUAL 4 AND "${ARGV0}" STREQUAL "Python3"
     AND ("${ARGV1}" STREQUAL "REQUIRED" OR "${ARGV1}" STREQUAL "QUIET")
     AND "${ARGV2}" STREQUAL "COMPONENTS" AND "${ARGV3}" STREQUAL "Interpreter"
     AND TARGET Python3::Interpreter AND Python3_EXECUTABLE)
    set(Python3_FOUND TRUE)
    set(Python3_Interpreter_FOUND TRUE)
    set(_answered TRUE)
  endif()
  if(NOT _answered)
    _find_package(${ARGV})
  endif()
endmacro()

if(COMMAND rosidl_find_package_idl)
  function(rosidl_find_package_idl var)
    if(NOT ARGC EQUAL 3)
      # not the call this file is about: the function of rosidl_cmake sets
      # the variable in the scope that called it, which is this one
      _rosidl_find_package_idl(${ARGV})
      set("${var}" "${${var}}" PARENT_SCOPE)
      return()
    endif()
    string(MAKE_C_IDENTIFIER "${ARGV1}_${ARGV2}" _key)
    get_property(_looked_up GLOBAL PROPERTY "_rosidl_find_package_idl_${_key}" SET)
    if(NOT _looked_up)
      _rosidl_find_package_idl(${ARGV})
      set_property(GLOBAL PROPERTY "_rosidl_find_package_idl_${_key}" "${${var}}")
    else()
      get_property(${var} GLOBAL PROPERTY "_rosidl_find_package_idl_${_key}")
    endif()
    set("${var}" "${${var}}" PARENT_SCOPE)
  endfunction()
else()
  message(STATUS "rosidl_find_package_idl() is not defined yet: the IDL files are looked up by every generator")
endif()

if(COMMAND normalize_path AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.20)
  function(normalize_path var path)
    list(LENGTH path _length)
    if(NOT _length EQUAL 1)
      # the error message is the one of ament_cmake_core
      _normalize_path("${var}" "${path}")
      set(${var} "${${var}}" PARENT_SCOPE)
      return()
    endif()
    if(path STREQUAL "" OR path MATCHES "^[A-Za-z]:" OR path MATCHES "^\\./" OR path MATCHES "/$"
       OR path MATCHES "^/(\\.\\./|\\.\\.$)" OR path MATCHES "\\\\")
      _normalize_path("${var}" "${path}")
      set(${var} "${${var}}" PARENT_SCOPE)
      return()
    endif()
    cmake_path(SET _normalized "${path}")
    cmake_path(NORMAL_PATH _normalized)
    if(_normalized STREQUAL "" OR _normalized STREQUAL "/" OR _normalized MATCHES "/$")
      # collapsed completely (ament_cmake_core says "."), up to the root, or
      # with a slash left at the end by a "..": the shapes where they differ
      _normalize_path(_normalized "${path}")
    endif()
    set(${var} "${_normalized}" PARENT_SCOPE)
  endfunction()
endif()
