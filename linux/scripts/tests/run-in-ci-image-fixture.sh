#!/usr/bin/env bash
# The run-in-ci-image suites' fake engine: each run's arguments land in DIR/run.args, its command alone in DIR/run.inner, its session bus as a line in DIR/run.bus.

_CI_FAKE_RUNNER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/run-in-ci-image.sh"

ci_fake_engine() {
  local w="$1"
  # The runner refuses an empty /workspace, so the runs mount a checkout with one file.
  mkdir -p "${w}/bin" "${w}/repo"
  : > "${w}/repo/.keep"
  # Every query answers with nothing; a run exits FAKE_RUN_RC.
  cat > "${w}/bin/nerdctl" <<EOF
#!/usr/bin/env bash
[ "\$1" = run ] || exit 0
printf '%s\n' "\$*" > "${w}/run.args"
printf '%s\n' "\${DBUS_SESSION_BUS_ADDRESS:-}" >> "${w}/run.bus"
printf '%s\n' "\${!#}" > "${w}/run.inner"
exit "\${FAKE_RUN_RC:-0}"
EOF
  chmod +x "${w}/bin/nerdctl"
  # The runner mounts the host's S3 key file on its own, so the suites point it at a path of their own.
  export KATAGLYPHIS_SCCACHE_S3_FILE="${w}/host-key/sccache-s3.env"
}

# ci_fake_run <dir> <repo> [runner options...]: one runner call over DIR's fake engine, its stderr in DIR/err; the host's S3 choice stays out, CI_FAKE_S3 sets one.
ci_fake_run() {
  local w="$1" repo="$2"
  shift 2
  rm -f "${w}/run.args" "${w}/run.bus"
  env -u KATAGLYPHIS_SCCACHE_S3 KATAGLYPHIS_SCCACHE_S3="${CI_FAKE_S3:-}" bash "${_CI_FAKE_RUNNER}" "${repo}" --engine "${w}/bin/nerdctl" --image example/ci:latest "$@" -- true 2>"${w}/err"
}
