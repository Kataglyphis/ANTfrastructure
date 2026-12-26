#!/usr/bin/env bash
# module-map-fixture.sh: libstdc++'s std module map in a modelled GCC prefix; the suites source it.

# module_map_tree <prefix>: the std source and the map in lib/ that names it
module_map_tree() {
  mkdir -p "$1/include/bits" "$1/lib"
  : > "$1/include/bits/std.cc"
  printf '{\n  "modules": [\n    {\n      "logical-name": "std",\n      "source-path": "../include/bits/std.cc"\n    }\n  ]\n}\n' \
    > "$1/lib/libstdc++.modules.json"
}

# module_map_link <libsubdir>: the link the riscv64 image shipped, which names a source beside the wrong folder
module_map_link() {
  mkdir -p "$1"
  ln -s ../../../libstdc++.modules.json "$1/libstdc++.modules.json"
}

# module_map_source <dir>: the source of the map in <dir>, counted from that folder as CMake does
module_map_source() { printf '%s/%s' "$1" "$(sed -n 's/.*"source-path": "\([^"]*\)".*/\1/p' "$1/libstdc++.modules.json")"; }
