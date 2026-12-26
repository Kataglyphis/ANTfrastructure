include("${CMAKE_CURRENT_LIST_DIR}/ProfileGuidedOptimization.cmake")

function(myproject_enable_coverage project_name)
  if(NOT
     CMAKE_BUILD_TYPE
     STREQUAL
     "Release")
    if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
      message(" -- ** Enabling coverage reporting**")
      # Atomic: threads that count one line at once otherwise lose counts or leave a negative one, and gcovr ends with 64.
      target_compile_options(${project_name} INTERFACE --coverage -fprofile-update=atomic -O0 -g)
      target_link_libraries(${project_name} INTERFACE --coverage)
    elseif(CMAKE_CXX_COMPILER_ID MATCHES ".*Clang")
      message(" -- ** Enabling coverage reporting**")
      if(MSVC)
        # lld-link rejects the coverage driver flags: compile via /clang: flags, link clang_rt.profile explicitly.
        target_compile_options(${project_name} INTERFACE /clang:-fprofile-instr-generate /clang:-fcoverage-mapping)
        kataglyphis_link_clang_profile_runtime(${project_name} "Coverage")
      else()
        target_compile_options(${project_name} INTERFACE -fprofile-instr-generate -fcoverage-mapping)
        target_link_options(
          ${project_name}
          INTERFACE
          -fprofile-instr-generate
          -fcoverage-mapping)
      endif()
    else()
      message(
        FATAL_ERROR
          "Coverage was requested (myproject_ENABLE_COVERAGE=ON) but is not supported for compiler "
          "'${CMAKE_CXX_COMPILER_ID}' on this platform. Configure with "
          "-Dmyproject_ENABLE_COVERAGE=OFF to turn coverage off.")
    endif()
  else()
    message("We do not enable coverage on release builds.")
  endif()
endfunction()
