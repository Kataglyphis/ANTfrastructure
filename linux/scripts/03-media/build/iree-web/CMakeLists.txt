# IREE's runtime behind bridge.c, for Emscripten. See docs/web-ai-runtimes.md § IREE
cmake_minimum_required(VERSION 3.26)
project(iree_web LANGUAGES C CXX)
option(IREE_ENABLE_THREADING "One build with threads for isolated pages, one without that also has WebGPU" OFF)
set(IREE_BUILD_COMPILER OFF CACHE BOOL "" FORCE)
set(IREE_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(IREE_BUILD_SAMPLES OFF CACHE BOOL "" FORCE)
set(IREE_BUILD_ALL_CHECK_TEST_MODULES OFF CACHE BOOL "" FORCE)
set(IREE_ENABLE_WERROR_FLAG OFF CACHE BOOL "" FORCE)
set(IREE_HAL_DRIVER_DEFAULTS OFF CACHE BOOL "" FORCE)
set(IREE_HAL_DRIVER_LOCAL_SYNC ON CACHE BOOL "" FORCE)
set(IREE_HAL_DRIVER_LOCAL_TASK ${IREE_ENABLE_THREADING} CACHE BOOL "" FORCE)
set(IREE_HAL_EXECUTABLE_LOADER_DEFAULTS OFF CACHE BOOL "" FORCE)
set(IREE_HAL_EXECUTABLE_LOADER_SYSTEM_LIBRARY ON CACHE BOOL "" FORCE)
set(IREE_HAL_EXECUTABLE_PLUGIN_DEFAULTS OFF CACHE BOOL "" FORCE)
add_compile_options(-msimd128 -matomics -include "${CMAKE_CURRENT_SOURCE_DIR}/plain-imports.h")
if(IREE_ENABLE_THREADING)
  # The threaded driver lays its commands out for 64-bit sizes.
  add_compile_definitions(IREE_DEVICE_SIZE_T=uint64_t PRIdsz=PRIu64)
endif()
add_subdirectory("${IREE_SOURCE}" iree EXCLUDE_FROM_ALL)
add_executable(iree-web bridge.c)
target_link_libraries(
  iree-web
  PRIVATE
    iree::runtime
    iree::async::util::proactor_pool
    iree::async::platform::js::proactor
    iree::hal::local::loaders::system_library_loader
    iree::hal::local::executable_plugin_manager
)
target_link_options(
  iree-web
  PRIVATE
    --no-entry
    -sMODULARIZE=1
    -sEXPORT_ES6=1
    -sENVIRONMENT=web,worker,node
    -sMAIN_MODULE=2
    -sSTACK_SIZE=1MB
    -sALLOW_MEMORY_GROWTH=1
    -sMAXIMUM_MEMORY=4GB
    -sEXPORTED_RUNTIME_METHODS=HEAPU8,UTF8ToString
    "-sEXPORTED_FUNCTIONS=@${CMAKE_CURRENT_SOURCE_DIR}/exports.txt"
)
set_target_properties(iree-web PROPERTIES LINK_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/exports.txt;${IREE_WEB_JS_LIBRARY}")
if(IREE_ENABLE_THREADING)
  target_link_libraries(iree-web PRIVATE iree::hal::drivers::local_task::task_driver iree::task)
  target_sources(iree-web PRIVATE threads.c)
  target_compile_options(iree-web PRIVATE -pthread)
  target_link_options(
    iree-web
    PRIVATE
      -pthread
      -sEXPORTED_RUNTIME_METHODS=HEAPU8,UTF8ToString,PThread
      "-sPTHREAD_POOL_SIZE=Module['threads']+1"
      -sDEFAULT_PTHREAD_STACK_SIZE=1MB
      -Wno-experimental
      -Wno-pthreads-mem-growth
  )
else()
  # Upstream builds the WebGPU driver with Bazel only.
  file(GLOB webgpu CONFIGURE_DEPENDS "${IREE_SOURCE}/runtime/src/iree/hal/drivers/webgpu/*.c")
  list(FILTER webgpu EXCLUDE REGEX "webgpu_driver\\.c$")
  target_sources(iree-web PRIVATE ${webgpu})
  target_link_libraries(
    iree-web
    PRIVATE
      iree::hal::drivers::local_sync::sync_driver
      iree::base::internal::arena
      iree::base::internal::flatcc::parsing
      iree::hal::utils::executable_header
      iree::hal::utils::files
      iree::schemas::executable_debug_info_c_fbs
      iree::schemas::webgpu_executable_def_c_fbs
  )
  target_link_options(iree-web PRIVATE "--js-library=${IREE_WEB_JS_LIBRARY}")
endif()
