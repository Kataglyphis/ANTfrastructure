#!/usr/bin/env bash
# The run-in-ci-image suites' fake engine: each run's arguments land in DIR/run.args.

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
exit "\${FAKE_RUN_RC:-0}"
EOF
  chmod +x "${w}/bin/nerdctl"
  # The runner mounts the host's S3 key file on its own, so the suites point it at a path of their own.
  export KATAGLYPHIS_SCCACHE_S3_FILE="${w}/host-key/sccache-s3.env"
}
