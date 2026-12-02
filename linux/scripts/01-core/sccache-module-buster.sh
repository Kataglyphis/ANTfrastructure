# shellcheck shell=bash
# Sourced by build drivers: a sccache cache-key suffix for C++ module interfaces (CON336, docs/build-cache-tiers.md#module-interfaces-and-the-cache-key-con336).

# sccache_module_buster <source-root>: the root's *.ixx contents and paths; build* trees are generated, so they are skipped.
sccache_module_buster() {
  local root="${1:?source root required}"
  (
    cd "${root}" || exit 1
    LC_ALL=C find . \( -name .git -o -name 'build*' \) -prune -o -type f -name '*.ixx' -print0 \
      | LC_ALL=C sort -z \
      | xargs -0 -r sha256sum \
      | sha256sum \
      | cut -c1-64
  )
}
