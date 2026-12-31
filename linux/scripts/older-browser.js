'use strict';

/** Runs in a page or a worker: takes away what Safari before 27.3 lacks, JSPI and relaxed SIMD, so each engine picks the build it would pick there. */
function olderBrowser() {
  delete WebAssembly.Suspending;
  delete WebAssembly.promising;
  // Relaxed SIMD is 0xfd and then an opcode from 0x100 to 0x113, two bytes in LEB128. An engine asks with a tiny module, never its own.
  const relaxed = (bytes) => bytes.byteLength < 256 && /(^|,)253,1(2[89]|3\d|4[0-7]),2(,|$)/.test(String(new Uint8Array(bytes.buffer || bytes)));
  const { validate, instantiate, CompileError } = WebAssembly;
  WebAssembly.validate = (bytes) => !relaxed(bytes) && validate.call(WebAssembly, bytes);
  WebAssembly.instantiate = async (source, ...rest) => {
    if (relaxed(source)) throw new CompileError('no relaxed SIMD here');
    return instantiate.call(WebAssembly, source, ...rest);
  };
}

module.exports = { olderBrowser };
