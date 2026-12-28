# Look for PCbuild in the base installation

Filed as a draft: [distutils#452](https://github.com/pypa/distutils/pull/452), branch `main`, base `936aa6e`.

## Verified

The new test fails without the change and passes with it on Windows. Run it with
`SETUPTOOLS_USE_DISTUTILS=stdlib`: setuptools otherwise swaps in its bundled copy and the checkout is not tested.
No extension was built from a source-build environment. The hub's own workaround is
`Install-CpythonInTreeImportLib` (WN50).
