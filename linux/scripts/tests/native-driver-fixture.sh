#!/usr/bin/env bash
# The shared/native header drivers compile and run under one owner, with the consumers' fatal warning set.

# Usage: t_native_driver_compile STANDARD SOURCE OUTPUT; a driver that does not build ends the suite.
t_native_driver_compile() {
  t_case "the driver compiles as $1 with the consumers warning set"
  t_assert_rc 0 "${CXX:-c++}" -std="$1" -Wall -Wextra -Wpedantic -Wshadow -Wconversion -Wsign-conversion \
    -Wold-style-cast -Wno-deprecated-declarations -Werror -I"${ROOT}/shared/native" -o "$3" "$2"
  [ -x "$3" ] || { t_summary; exit 1; }
}

# Usage: t_native_scenario DRIVER NAME; the driver's verdict on NAME in a fresh scratch tree beside the driver.
t_native_scenario() {
  local tree="${1%/*}/$2"
  mkdir -p "${tree}"
  "$1" "$2" "${tree}"
}
