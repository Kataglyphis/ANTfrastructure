#!/usr/bin/env bash
# Under android/ because Dockerfile.android COPYs only that dir; see docs/linux-cross-failures.md#litert-configure-fatal-expected-flush-after-ref-listing

# Array form, for the call sites that build a cmake argv; the match takes the mirror URL eigen.cmake names since v2.5.0 and the gitlab one it named before.
LITERT_EIGEN_FETCH_FLAGS=(
    "-DOVERRIDABLE_FETCH_CONTENT_GIT_REPOSITORY_AND_TAG_TO_URL_eigen=ON"
    "-DOVERRIDABLE_FETCH_CONTENT_eigen_MATCH=^https://(storage[.]googleapis[.]com/mirror[.]tensorflow[.]org/)?gitlab[.]com/(.*)$"
    '-DOVERRIDABLE_FETCH_CONTENT_eigen_REPLACE=https://storage.googleapis.com/mirror.tensorflow.org/gitlab.com/\2;https://gitlab.com/\2'
)

# EXTRA_CMAKE_FLAGS is word-split, so flags stay space-free; subshell IFS because callers run under IFS=$'\n\t'.
litert_eigen_fetch_flags_str() {
    (IFS=' '; printf '%s' "${LITERT_EIGEN_FETCH_FLAGS[*]}")
}
