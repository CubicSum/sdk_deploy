#
# The library of rosidl_generator_c in a few translation units instead of one
# per file. It holds three small C files per interface: the functions, the
# type support and the type description, sixty for the twenty messages and
# the service of drdds, each with a compiler of its own, each parsing the
# headers of the interface and of rosidl again. The fixed cost of a
# translation unit is most of the time of these files, and starting a
# compiler is what the onboard computer of the S10 is slowest at. So the
# functions go into one unit, the type support into another (UNITY_BUILD
# with two groups).
#
# The descriptions cannot simply be included together: every one defines
# arrays of file scope with the same names, toplevel_type_raw_source and the
# type name and the expected hash of every referenced type. Their unit is
# written when the package is built, after the generator ran, by
# description_one_unit.cmake: before each file is included, its own arrays
# of file scope get another name with #define, and the names are dropped
# after the include. The generated files themselves are not touched, and no
# exported symbol changes: the arrays are static.
#
# Usage, in the package that defines the interfaces, after
# rosidl_generate_interfaces():
#   include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/c_generator_one_unit.cmake")
#   drdds_c_generator_one_unit(${PROJECT_NAME}__rosidl_generator_c)

function(drdds_c_generator_one_unit library)
  if(NOT TARGET ${library})
    return()
  endif()
  get_target_property(_sources ${library} SOURCES)
  set(_descriptions "")
  foreach(_source IN LISTS _sources)
    if(_source MATCHES "__description\\.c$")
      list(APPEND _descriptions "${_source}")
    elseif(_source MATCHES "__functions\\.c$")
      set_property(SOURCE "${_source}" PROPERTY UNITY_GROUP "functions")
    elseif(_source MATCHES "__type_support\\.c$")
      set_property(SOURCE "${_source}" PROPERTY UNITY_GROUP "type_support")
    endif()
  endforeach()
  if(NOT _descriptions)
    return()
  endif()
  # The description files are included by the unit, not compiled on their
  # own. The unit is not written into the directory of the generator, which
  # is installed.
  foreach(_source IN LISTS _descriptions)
    set_property(SOURCE "${_source}" PROPERTY HEADER_FILE_ONLY TRUE)
  endforeach()
  set(_dir "${CMAKE_CURRENT_BINARY_DIR}/c_generator_one_unit")
  file(MAKE_DIRECTORY "${_dir}")
  set(_list "${_dir}/${library}__descriptions.txt")
  file(WRITE "${_list}" "${_descriptions}\n")
  set(_unit "${_dir}/${library}__description.c")
  add_custom_command(
    OUTPUT "${_unit}"
    COMMAND "${CMAKE_COMMAND}"
      "-DSOURCES_FILE=${_list}"
      "-DOUTPUT=${_unit}"
      -P "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/description_one_unit.cmake"
    DEPENDS ${_descriptions} "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/description_one_unit.cmake"
    COMMENT "Writing the translation unit of the type descriptions of ${PROJECT_NAME}"
    VERBATIM)
  set_property(SOURCE "${_unit}" PROPERTY GENERATED TRUE)
  target_sources(${library} PRIVATE "${_unit}")
  # by group (the functions, the type support, the unit of the descriptions),
  # not in batches of a fixed size
  set_property(TARGET ${library} PROPERTY UNITY_BUILD TRUE)
  set_property(TARGET ${library} PROPERTY UNITY_BUILD_MODE GROUP)
  set_property(TARGET ${library} PROPERTY UNITY_BUILD_BATCH_SIZE 64)
endfunction()
