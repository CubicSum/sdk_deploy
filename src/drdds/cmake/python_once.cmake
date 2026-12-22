#
# The Python interpreter is looked up once, not once per generator.
#
# Every generator module of rosidl asks for the interpreter again when
# rosidl_generate_interfaces() loads it: find_package(Python3 REQUIRED
# COMPONENTS Interpreter), ten times for this package. Every ask makes CMake
# start the interpreter several times, to check that it runs and which
# version it is: about a hundred starts, one after the other, taking more than
# half of the time of configuring this package on the arm64 runner of the
# bench, and more still where starting a process takes longer, like on the
# onboard computer of the S10. The interpreter found first does not change
# while a package is being configured, so the asks that follow are answered
# from that result.
#
# Include this file after find_package(rosidl_default_generators REQUIRED):
# ament_cmake has found the interpreter by then. Include it at the scope of
# the package's CMakeLists.txt; from there on, this macro takes the place of
# find_package() for the package.
#
# Only that one call is answered from the first result. Any other call (a
# version, another component such as Development, any other package) goes to
# CMake's own find_package(), which keeps its name with a leading underscore.
# It is a macro, not a function, so that what CMake's find_package() sets
# still lands in the scope of the caller, as it would without this file.

macro(find_package)
  if(ARGC EQUAL 4 AND ARGV0 STREQUAL "Python3" AND ARGV1 STREQUAL "REQUIRED"
     AND ARGV2 STREQUAL "COMPONENTS" AND ARGV3 STREQUAL "Interpreter"
     AND TARGET Python3::Interpreter AND Python3_EXECUTABLE)
    set(Python3_FOUND TRUE)
    set(Python3_Interpreter_FOUND TRUE)
  else()
    _find_package(${ARGV})
  endif()
endmacro()
