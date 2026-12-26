#!/usr/bin/env bash
# python-app-bundle.sh's console-script launchers against python-app-deb-depends.py's isolated_entry_ready: every variant the builder writes passes, a line it does not write fails; not covered: the interpreter launcher, the startup probe, a launcher's run.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPT_DIR="${TESTS_DIR}/../06-packaging"
SUBJECT="${SCRIPT_DIR}/python-app-bundle.sh"
CHECKER="${SCRIPT_DIR}/python-app-deb-depends.py"
# The builder's own path constant, so flet_launcher_env writes the export the copy uses.
eval "$(grep '^FLET_BUNDLE_DIR=' "${SUBJECT}")"
for fn in flet_launcher_env gst_launcher_env entry_launcher; do eval "$(t_fn_src "${SUBJECT}" "${fn}")"; done
work="$(t_mktemp -d)"

# _entry_ready <bundle> <script>: the checker's verdict on <bundle>/bin/<script>, True or False.
_entry_ready() {
  python3 -I -c 'import importlib.util, sys
from pathlib import Path
checker = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(checker.parent))
spec = importlib.util.spec_from_file_location("deb_depends", checker)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
print(module.isolated_entry_ready(Path(sys.argv[2]).resolve(), sys.argv[3]))' "${CHECKER}" "$1" "$2"
}

# _bundle <name> <gst true|false> <flet true|false>: a bundle whose bin/demo-cli is the builder's launcher for that variant.
_bundle() {
  local dir="${work}/$1"
  mkdir -p "${dir}/bin"
  entry_launcher demo-cli demo.cli:main DEMO_DATA share/demo "$(gst_launcher_env demo-app "$2")" "$(flet_launcher_env "$3")" > "${dir}/bin/demo-cli"
  printf '%s' "${dir}"
}

t_case "every launcher variant the builder writes passes the entry check"
for gst in false true; do
  for flet in false true; do
    t_assert_eq "True" "$(_entry_ready "$(_bundle "variant-${gst}-${flet}" "${gst}" "${flet}")" demo-cli)" "GStreamer ${gst}, Flet ${flet}"
  done
done

t_case "a host's versioned GStreamer names do not reach the program"
t_assert_contains "$(cat "$(_bundle names true false)/bin/demo-cli")" $'\nunset GST_PLUGIN_PATH_1_0 GST_PLUGIN_SCANNER_1_0 GST_REGISTRY_1_0\n' "GStreamer reads them before the plain ones"

t_case "GStreamer's launcher lines fail where gstreamer-bundle.sh refuses to write them"
t_assert_fails gst_launcher_env 'demo app' true

t_case "a launcher line the builder does not write fails the entry check"
dir="$(_bundle extra true true)"
sed -i 's|^exec |export LD_PRELOAD="$root/x.so"\nexec |' "${dir}/bin/demo-cli"
t_assert_eq "False" "$(_entry_ready "${dir}" demo-cli)" "an extra export before exec"
dir="$(_bundle unisolated false true)"
sed -i 's| -I -B | -B |' "${dir}/bin/demo-cli"
t_assert_eq "False" "$(_entry_ready "${dir}" demo-cli)" "an interpreter started without -I"
dir="$(_bundle dropped false false)"
sed -i '6d' "${dir}/bin/demo-cli"
t_assert_eq "False" "$(_entry_ready "${dir}" demo-cli)" "one blank line short, the shape before the Flet line"

t_summary
