# doc_doxygen runs Doxygen on the caller's Doxyfile.in, which includes Doxyfile.base.in's shared settings as Doxyfile.base.
function(enable_doxygen)
  option(BUILD_DOC "Build documentation" ON)

  if(BUILD_DOC AND NOT WIN32)
    find_package(Doxygen)
    if(DOXYGEN_FOUND)
      # Doxygen looks an @INCLUDE up in its working directory.
      configure_file(
        ${CMAKE_CURRENT_FUNCTION_LIST_DIR}/Doxyfile.base.in
        ${CMAKE_CURRENT_BINARY_DIR}/Doxyfile.base
        @ONLY
      )
      configure_file(${CMAKE_CURRENT_SOURCE_DIR}/Doxyfile.in ${CMAKE_CURRENT_BINARY_DIR}/Doxyfile @ONLY)
      # Not part of ALL: only a docs lane reads the output, and every other build would pay for its graphs.
      add_custom_target(
        doc_doxygen
        COMMAND ${DOXYGEN_EXECUTABLE} ${CMAKE_CURRENT_BINARY_DIR}/Doxyfile
        WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}
        COMMENT "Generating API documentation with Doxygen"
        VERBATIM
      )
      message(STATUS "Doxygen: the target doc_doxygen writes the API documentation")
    else()
      message(STATUS "Doxygen not found: this tree has no doc_doxygen target")
    endif()
  endif()
endfunction()
