#!/usr/bin/env bash
# One owner for patching a branch of LiteRT's vendors CMakeLists out; see docs/qnn-linux.md#no-staged-sdk-upstreams-unhashed-15-gb-download

# <vendors file> <marker> <anchor> <why>: replaces <anchor> by if(FALSE) under a marker comment, once; a moved anchor fails.
litert_vendors_branch_off() {
    local vendors="$1" marker="$2" anchor="$3" why="$4"
    if grep -q -e "${marker}" "${vendors}"; then return 0; fi
    python3 - "${vendors}" "${marker}" "${anchor}" "${why}" <<'PY'
import sys

p, marker, needle, why = sys.argv[1:5]
with open(p, encoding='utf-8') as fh:
    s = fh.read()
if needle not in s:
    sys.exit(f"{why}: anchor '{needle}' not found -- upstream changed")
s = s.replace(needle, f"# {marker}: {why}\nif(FALSE)", 1)
with open(p, 'w', encoding='utf-8', newline='') as fh:
    fh.write(s)
PY
}
