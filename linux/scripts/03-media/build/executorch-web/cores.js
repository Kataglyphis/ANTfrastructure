// The page's `threads` in place of every core: ExecuTorch starts one thread per core that Emscripten reports, and the pool holds no more than these.
addToLibrary({
  emscripten_num_logical_cores: () => Module['threads'] || 1,
});
