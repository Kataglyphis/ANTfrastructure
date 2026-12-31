# 2026-12-31 — The include report skips a unit whose header imports a module

- `code_quality_find_iwyu_files` follows the includes under its roots. It looked for an `import` in the unit alone, so a
  test that got one through a header reached IWYU, which cannot read modules, and the static analysis turned red.
