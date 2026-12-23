#
# Writes the translation unit that includes every type description source of
# rosidl_generator_c, run by the rule that c_generator_one_unit.cmake adds:
#
#   cmake -DSOURCES_FILE=<file with the sources, one per line> -DOUTPUT=<unit> \
#         -P description_one_unit.cmake
#
# Every description file defines arrays of file scope whose names are the same
# in all of them (toplevel_type_raw_source, and the type name and the expected
# hash of every referenced type). Before a file is included, each array of
# file scope it defines gets a name of its own with #define; after the include
# the names are dropped again. The file itself is not changed.

if(NOT DEFINED SOURCES_FILE OR NOT DEFINED OUTPUT)
  message(FATAL_ERROR "description_one_unit.cmake: SOURCES_FILE and OUTPUT are required")
endif()
file(READ "${SOURCES_FILE}" _list)
string(STRIP "${_list}" _list)
string(REPLACE "\n" ";" _sources "${_list}")

set(_unit "/* Written by the build, cmake/description_one_unit.cmake: the type descriptions of the interfaces in one translation unit. */")
set(_i 0)
foreach(_source IN LISTS _sources)
  if(NOT EXISTS "${_source}")
    message(FATAL_ERROR "description_one_unit.cmake: ${_source} was not generated")
  endif()
  file(READ "${_source}" _text)
  # a definition of file scope: "static <type> <name> = ..." or "static <type> <name>[N] = ..."
  string(REGEX MATCHALL "(^|\n)static [^\n=]*[ \t*]([A-Za-z_][A-Za-z0-9_]*)[ \t]*(\\[[0-9]*\\][ \t]*)*="
    _definitions "${_text}")
  set(_names "")
  foreach(_definition IN LISTS _definitions)
    string(REGEX REPLACE "(^|\n)static [^\n=]*[ \t*]([A-Za-z_][A-Za-z0-9_]*)[ \t]*(\\[[0-9]*\\][ \t]*)*=" "\\2"
      _name "${_definition}")
    list(APPEND _names "${_name}")
  endforeach()
  string(APPEND _unit "\n\n/* ${_source} */\n")
  foreach(_name IN LISTS _names)
    string(APPEND _unit "#define ${_name} ${_name}__${_i}\n")
  endforeach()
  string(APPEND _unit "#include \"${_source}\"\n")
  foreach(_name IN LISTS _names)
    string(APPEND _unit "#undef ${_name}\n")
  endforeach()
  math(EXPR _i "${_i} + 1")
endforeach()
file(WRITE "${OUTPUT}" "${_unit}\n")
