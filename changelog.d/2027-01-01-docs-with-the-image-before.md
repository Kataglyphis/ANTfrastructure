# 2027-01-01 — Docs build with an image from before the last pin

- A consumer's docs stopped with `python3 (...) lacks markdown-it-py 4.4.0` from the day the pin moved until the next image
  was out. `dartdoc_build_prepare_python_env` now takes the image's parser when its major version is the pinned one, and
  warns ([the renderer's Python](../docs/shared-script-libraries.md#the-renderers-python)). The image's own check still
  wants the exact version.
