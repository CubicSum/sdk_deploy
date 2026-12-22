#
# The introspection code of an interface package in one translation unit, with
# the files in the order of their types.
#
# Every file that rosidl_typesupport_introspection_cpp generates specializes
# get_message_type_support_handle() for its type and uses the handles of the
# types that type is made of. Compiled apart, the order of the files does not
# matter; in one translation unit a specialization has to come before its
# first use, or the compiler instantiates the template from its declaration
# and rejects the specialization that follows. So the files are ordered as
# the types are: what a type is made of comes first.
#
# What a type is made of is read from the interface files of the package: a
# line of a .msg or .srv file that declares a field whose type is a message of
# the package (a field of a type of another package is nothing to order: its
# handle comes from that package's library). The order is alphabetical among
# the types that could go at the same place, so that it is the same on every
# machine.
#
# The symbols the library defines are the same as with one file per object:
# every specialization is still there, once.

# CamelCase to lower_snake_case, as rosidl names the files of a type.
function(drdds_type_file_name var name)
  string(REGEX REPLACE "([A-Z])" "_\\1" _snake "${name}")
  string(TOLOWER "${_snake}" _snake)
  string(REGEX REPLACE "^_" "" _snake "${_snake}")
  set(${var} "${_snake}" PARENT_SCOPE)
endfunction()

function(drdds_introspection_one_unit library package source_dir)
  # the types of the package, by name
  set(_names "")
  foreach(_kind msg srv)
    file(GLOB _files RELATIVE "${source_dir}/${_kind}"
      "${source_dir}/${_kind}/*.msg" "${source_dir}/${_kind}/*.srv")
    foreach(_file IN LISTS _files)
      get_filename_component(_name "${_file}" NAME_WE)
      list(APPEND _names "${_name}")
    endforeach()
  endforeach()
  if(NOT _names)
    return()
  endif()
  list(SORT _names)

  # what each type is made of, among the types of the package
  foreach(_name IN LISTS _names)
    set(_made_of_${_name} "")
    foreach(_kind msg srv)
      set(_file "${source_dir}/${_kind}/${_name}.${_kind}")
      if(EXISTS "${_file}")
        file(STRINGS "${_file}" _lines)
        foreach(_line IN LISTS _lines)
          # a field: a type, an optional array size, a name, nothing after it
          # (a constant has "= value" after the name)
          if(_line MATCHES "^([A-Za-z0-9_/]+)(\\[[0-9]*\\])?[ \t]+[A-Za-z0-9_]+[ \t]*(#.*)?$")
            string(REGEX REPLACE "\\[[0-9]*\\]$" "" _type "${CMAKE_MATCH_1}")
            if(_type IN_LIST _names AND NOT _type STREQUAL _name)
              list(APPEND _made_of_${_name} "${_type}")
            endif()
          endif()
        endforeach()
      endif()
    endforeach()
  endforeach()

  # the order: a type once every type it is made of is placed
  set(_order "")
  set(_remaining "${_names}")
  while(_remaining)
    set(_placed FALSE)
    foreach(_name IN LISTS _remaining)
      set(_ready TRUE)
      foreach(_dependency IN LISTS _made_of_${_name})
        if(NOT _dependency IN_LIST _order)
          set(_ready FALSE)
          break()
        endif()
      endforeach()
      if(_ready)
        list(APPEND _order "${_name}")
        list(REMOVE_ITEM _remaining "${_name}")
        set(_placed TRUE)
      endif()
    endforeach()
    if(NOT _placed)
      # types made of each other: nothing to order, they go last as they are
      break()
    endif()
  endwhile()

  # the files of the library in that order; whatever is not one of these
  # files goes last, as it was
  get_target_property(_sources ${library} SOURCES)
  set(_ordered "")
  foreach(_name IN LISTS _order)
    drdds_type_file_name(_file_name "${_name}")
    foreach(_source IN LISTS _sources)
      get_filename_component(_stem "${_source}" NAME_WE)
      if(_stem STREQUAL "${_file_name}__type_support")
        list(APPEND _ordered "${_source}")
      endif()
    endforeach()
  endforeach()
  foreach(_source IN LISTS _sources)
    if(NOT _source IN_LIST _ordered)
      list(APPEND _ordered "${_source}")
    endif()
  endforeach()
  set_property(TARGET ${library} PROPERTY SOURCES ${_ordered})
  set_property(TARGET ${library} PROPERTY UNITY_BUILD TRUE)
  set_property(TARGET ${library} PROPERTY UNITY_BUILD_BATCH_SIZE 64)
endfunction()
