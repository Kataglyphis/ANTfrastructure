# ExecuTorch's JavaScript API, its kernels and its backends as one ES module; upstream links no such file. See docs/web-ai-runtimes.md § ExecuTorch
cmake_minimum_required(VERSION 3.29)
project(executorch-web C CXX)

option(EXECUTORCH_WEB_THREADS "Run the kernels on several threads" OFF)
add_compile_options(-msimd128)
if(EXECUTORCH_WEB_THREADS)
  add_compile_options(-pthread)
endif()

add_subdirectory("${EXECUTORCH_SOURCE}" executorch)

file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/none.cpp" "")
add_executable(executorch-web "${CMAKE_CURRENT_BINARY_DIR}/none.cpp")
target_link_libraries(executorch-web PRIVATE executorch_wasm executorch_backends)
target_link_options(
  executorch-web
  PRIVATE
    -sMODULARIZE=1
    -sEXPORT_ES6=1
    -sENVIRONMENT=web,worker,node
    -sSTACK_SIZE=1MB
    -sALLOW_MEMORY_GROWTH=1
    -sMAXIMUM_MEMORY=4GB
)
if(EXECUTORCH_WEB_THREADS)
  # pthreadpool's own CMake file gives every browser build a shim that runs the kernels on one thread.
  get_target_property(pool pthreadpool SOURCES)
  if(NOT "src/shim.c" IN_LIST pool)
    message(FATAL_ERROR "pthreadpool no longer builds src/shim.c for the browser: ${pool}")
  endif()
  list(REMOVE_ITEM pool src/shim.c)
  set_property(
    TARGET pthreadpool
    PROPERTY SOURCES ${pool} src/portable-api.c src/memory.c src/pthreads.c src/fastpath.c
  )

  set(cores "${CMAKE_CURRENT_SOURCE_DIR}/cores.js")
  set_target_properties(executorch-web PROPERTIES LINK_DEPENDS "${cores}")
  target_link_options(
    executorch-web
    PRIVATE
      -pthread
      "SHELL:--js-library ${cores}"
      "-sPTHREAD_POOL_SIZE=Module['threads']"
      -sEXPORTED_RUNTIME_METHODS=PThread
      -sDEFAULT_PTHREAD_STACK_SIZE=1MB
      -Wno-pthreads-mem-growth
  )
endif()
