#!/usr/bin/env bash
# run-in-ci-image.sh's cache defaults: the sccache volume, RUSTC_WRAPPER, KATAGLYPHIS_IN_CONTAINER and the status line, over a fake engine. See docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/run-in-ci-image-fixture.sh"

w="$(mktemp -d)"
trap 'rm -rf "${w}"' EXIT
ci_fake_engine "${w}"
# A checkout whose directory name needs lowercasing and has a character a volume name cannot hold.
mkdir -p "${w}/My Repo"
: > "${w}/My Repo/.keep"

# _run <repo> [runner options...]: one runner call over the fake engine, its stderr in ${w}/err.
_run() { ci_fake_run "${w}" "$@"; }

t_case "with no volume at the sccache directory the run mounts <repo>-sccache there and says so"
_run "${w}/repo"
t_assert_eq 0 "$?" "a default run exits 0"
t_assert_grep "${w}/run.args" '--mount type=volume,source=repo-sccache,target=/var/cache/sccache '
t_assert_grep "${w}/err" '^run-in-ci-image.sh: sccache: disk level volume repo-sccache at /var/cache/sccache [(]default[)], S3 level off'

t_case "the volume name is the checkout's directory name, lowercased, with anything a name cannot hold as a dash"
_run "${w}/My Repo"
t_assert_grep "${w}/run.args" 'source=my-repo-sccache,target=/var/cache/sccache'

t_case "a caller's own volume at the sccache directory wins"
_run "${w}/repo" --volume mine:/var/cache/sccache
t_assert_eq 1 "$(grep -o 'target=/var/cache/sccache' "${w}/run.args" | wc -l | tr -d ' ')" "one mount at the sccache directory"
t_assert_grep "${w}/run.args" 'source=mine,target=/var/cache/sccache'
t_assert_grep "${w}/err" 'disk level volume mine at /var/cache/sccache, S3 level'

t_case "a caller's volume above an SCCACHE_DIR the caller sets holds the disk level, so no default joins it"
_run "${w}/repo" --volume build:/build --env SCCACHE_DIR=/build/sccache
t_assert_no_grep "${w}/run.args" 'repo-sccache'
t_assert_grep "${w}/err" 'disk level volume build at /build, S3 level'

t_case "with an SCCACHE_DIR and no volume the default volume goes to that directory"
_run "${w}/repo" --env SCCACHE_DIR=/cache/sccache
t_assert_grep "${w}/run.args" 'source=repo-sccache,target=/cache/sccache'

t_case "--no-sccache-volume mounts nothing and says the disk level dies with the container"
_run "${w}/repo" --no-sccache-volume
t_assert_no_grep "${w}/run.args" 'sccache,target='
t_assert_grep "${w}/err" 'disk level /var/cache/sccache in the container, gone after the run [(]--no-sccache-volume[)], S3 level'

t_case "without a caller's RUSTC_WRAPPER the container takes the image's launcher, else the checkout's hub copy"
_run "${w}/repo"
t_assert_grep "${w}/run.args" 'for __rw in /opt/scripts/core/sccache-launcher.sh /workspace/third_party/ANTfrastructure/linux/scripts/01-core/sccache-launcher.sh; do'
t_assert_grep "${w}/run.args" 'export RUSTC_WRAPPER='
t_assert_grep "${w}/err" 'RUSTC_WRAPPER the guarded launcher, resolved in the container;'

t_case "the in-container choice takes the first launcher that exists and sets none when neither does"
# shellcheck disable=SC2016 # the snippet is run by the inner bash.
snippet="$(sed -n 's/.*\(for __rw in [^;]*; do .*; fi; \).*/\1/p' "${w}/run.args" | sed "s#/opt/scripts/core#${w}/image#; s#/workspace/third_party#${w}/checkout#")"
mkdir -p "${w}/image" "${w}/checkout/ANTfrastructure/linux/scripts/01-core"
printf '#!/bin/sh\n' > "${w}/checkout/ANTfrastructure/linux/scripts/01-core/sccache-launcher.sh"
chmod +x "${w}/checkout/ANTfrastructure/linux/scripts/01-core/sccache-launcher.sh"
t_assert_eq "${w}/checkout/ANTfrastructure/linux/scripts/01-core/sccache-launcher.sh" \
  "$(RUSTC_WRAPPER='' bash -c "${snippet} printf '%s' \"\${RUSTC_WRAPPER}\"" 2>/dev/null)" "the checkout's copy without an image copy"
cp "${w}/checkout/ANTfrastructure/linux/scripts/01-core/sccache-launcher.sh" "${w}/image/sccache-launcher.sh"
t_assert_eq "${w}/image/sccache-launcher.sh" \
  "$(RUSTC_WRAPPER='' bash -c "${snippet} printf '%s' \"\${RUSTC_WRAPPER}\"" 2>/dev/null)" "the image's copy first"
rm -rf "${w}/image" "${w}/checkout"
t_assert_eq "" "$(RUSTC_WRAPPER='' bash -c "${snippet} printf '%s' \"\${RUSTC_WRAPPER}\"" 2>/dev/null)" "no launcher, no wrapper"

t_case "a caller's RUSTC_WRAPPER, the empty opt-out too, wins"
_run "${w}/repo" --env RUSTC_WRAPPER=
t_assert_no_grep "${w}/run.args" 'for __rw in'
t_assert_grep "${w}/run.args" '-e RUSTC_WRAPPER= '
t_assert_grep "${w}/err" "RUSTC_WRAPPER the caller's;"

t_case "KATAGLYPHIS_IN_CONTAINER=1 reaches the run unless the caller sets it"
_run "${w}/repo"
t_assert_grep "${w}/run.args" '-e KATAGLYPHIS_IN_CONTAINER=1 '
t_assert_grep "${w}/err" '; KATAGLYPHIS_IN_CONTAINER=1$'
_run "${w}/repo" --env KATAGLYPHIS_IN_CONTAINER=0
t_assert_no_grep "${w}/run.args" 'KATAGLYPHIS_IN_CONTAINER=1'
t_assert_grep "${w}/run.args" '-e KATAGLYPHIS_IN_CONTAINER=0 '
t_assert_grep "${w}/err" '; KATAGLYPHIS_IN_CONTAINER=0$'

t_case "rootless nerdctl sees no session bus, in the hand-over of a volume and in the run; root's nerdctl and docker keep the caller's"
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/caller
hidden=unix:path=/nonexistent
[ "$(id -u)" -ne 0 ] || hidden="${DBUS_SESSION_BUS_ADDRESS}"
_run "${w}/repo" --user 1000:1000 --volume cache:/cache
t_assert_eq "${hidden} ${hidden}" "$(paste -sd' ' "${w}/run.bus")" "nerdctl's two runs"
cp "${w}/bin/nerdctl" "${w}/bin/docker"
_run "${w}/repo" --engine "${w}/bin/docker"
t_assert_eq "${DBUS_SESSION_BUS_ADDRESS}" "$(cat "${w}/run.bus")" "docker's run"
unset DBUS_SESSION_BUS_ADDRESS

t_case "a HOME the image does not have is created, so git's trust in the checkout is written"
_run "${w}/repo" --env HOME=/tmp/home
sed "s#/workspace#${w}/repo#g" "${w}/run.inner" > "${w}/inner.sh"
# Without the harness's own GIT_CONFIG_GLOBAL, so HOME decides where git writes.
_at_home() { env -u GIT_CONFIG_GLOBAL HOME="${w}/new/home" "$@"; }
t_assert_eq 0 "$(t_rc _at_home bash "${w}/inner.sh")" "the command itself runs"
t_assert_eq '*' "$(_at_home git config --global --get-all safe.directory)" "every directory is trusted"

t_summary
