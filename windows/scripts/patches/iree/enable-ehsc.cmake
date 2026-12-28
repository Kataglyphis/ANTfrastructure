# MLIR's nanobind targets get no /EH under clang-cl; directory scope survives LLVM's flag stripping and skips custom commands.
if(MSVC)
  add_compile_options($<$<COMPILE_LANGUAGE:CXX>:/EHsc>)
endif()
