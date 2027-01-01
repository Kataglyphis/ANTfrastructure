# PyAV: the wheel and its source

`03-media/build/pyav/build-pyav.sh` builds the `av` wheel and its free-threaded twin against the image's FFmpeg.

## How the wheel is built

- **Source.** The PyPI sdist, as on Windows. The Git tag lacks the generated Cython sources.
- **Checksum.** `03-media/build/pyav/sdist.sha256` names the sdist, so it moves with `PYAV_VERSION`. It is not in
  `versions.env`, because every edit there rebuilds the compiler image.
- **Link.** PyAV puts all its modules into one library, `av._bundle`, and compiles with `-flto`. The image links with lld,
  which turns GCC's slim LTO objects into an empty library without an error. So the script passes `-ffat-lto-objects`.
  [PyAV#2657](https://github.com/PyAV-Org/PyAV/issues/2657) offers the fix upstream.
- **Failure.** The media stage stops when PyAV does not build, or when its library exports no init function.

`test-pyav-sdist.sh` covers all four with a stub build. Only the media stage proves that the real wheel loads.
