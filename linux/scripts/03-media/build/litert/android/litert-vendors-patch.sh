#!/usr/bin/env bash
# One owner for switching a LiteRT vendor off; see docs/qnn-linux.md#no-staged-sdk-upstreams-unhashed-15-gb-download

# <out array> <vendors file> <option> <anchor>: appends -D<option>:BOOL=OFF once <anchor> shows the option still gates that vendor; CMake ignores an unknown -D, so a moved anchor fails.
litert_vendor_off() {
    local -n _lvo_out="$1"
    local vendors="$2" option="$3" anchor="$4"
    if ! grep -qF -e "${anchor}" "${vendors}" 2>/dev/null; then
        printf '[FATAL] LiteRT %s: anchor %s not found in %s -- upstream changed\n' "${option}" "${anchor}" "${vendors}" >&2
        return 1
    fi
    _lvo_out+=("-D${option}:BOOL=OFF")
}
