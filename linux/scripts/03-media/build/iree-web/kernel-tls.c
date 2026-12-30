// Emscripten calls this in every side module it loads into a thread; IREE's kernels have no thread-local data.
void* _emscripten_tls_init(void) { return 0; }
