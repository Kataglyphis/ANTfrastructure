# Look for PCbuild in the base installation

Target: pypa/distutils, branch `main`. Base commit: `936aa6e`.

## Text to post

In a virtual environment, `sys.exec_prefix` points to the environment, which has no `PCbuild`
directory. Extensions built from a venv of a CPython source build then fail to find the import
library. `sys.base_exec_prefix` points to the CPython tree in both cases.

Fixes pypa/setuptools#3325.

## Verified

The new test fails without the change and passes with it on Windows. The hub's own workaround is
`Install-CpythonInTreeImportLib` (WN50).
