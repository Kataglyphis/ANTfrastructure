<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux package launchers

Part of [Linux packages that run outside the image](linux-build-basics.md#linux-packages-that-run-outside-the-image).
That page explains the ELF closure walker and why glibc travels. This one owns the list of glibc's libraries, what a
launcher does to the program's environment, and the script that puts GStreamer into a bundle.

## One list of glibc's libraries

`linux/scripts/06-packaging/glibc-sonames.txt` holds one name per line. Three scripts read it:

| Script | What it does with the names |
| --- | --- |
| `elf-closure.sh` | leaves them to the system, by default and with `--glibc-system` |
| `bundle-loader.sh` | copies all that the image has into the bundle's `glibc/`, beside its loader |
| `patchelf-keep-glibc.sh` | keeps CPack's AppImage generator from patching them |

A Bash script sources `glibc-sonames.sh` beside it and calls `glibc_sonames ARRAY`. That fails when the list is missing or
names no `libc.so.6`. CMake reads the same names:

```cmake
file(STRINGS "${HUB}/linux/scripts/06-packaging/glibc-sonames.txt" names REGEX "^[^#]")
```

`ld-linux*.so*` is the one pattern, because the loader's name differs per CPU. Every other line is a full name.

**What is listed.** Every library that glibc installs and that a program is linked with, or that a name lookup loads.
These libraries call private functions of the `libc.so.6` they were built with. A copy from another glibc can therefore
fail to load.

- `libmvec.so.1` holds the vector versions of math functions. A program that needs it gets glibc's own, never a copy in the
  package's `lib/`.
- The `libnss_*` modules are loaded when a program looks up a user or a host, as `/etc/nsswitch.conf` on the host asks.
  Without a bundled module, the bundled libc would load the host's older one.
- glibc has linked nothing new with `libnsl.so.1` since 2.32. It still travels, because an old library can name it and the
  closure copies no listed library.

**What is not listed.** `libBrokenLocale.so.1` and `libthread_db.so.1` call no private function, so they behave like any
other library. `libc_malloc_debug.so.0`, `libmemusage.so` and `libpcprofile.so` load only when somebody preloads them.

`tests/test-glibc-sonames.sh` compares the list with the `libc6` package of the machine it runs on. A glibc that installs a
new library fails there until someone has decided on it.

`--glibc-system` is for a package that takes glibc from the system but carries the GL dispatch libraries. The default
leaves both to the host, and `--no-default-system` leaves neither.

## The launcher's environment

`bundle-loader.sh` can write two kinds of lines into the launcher. Both hold on the host's glibc and on the bundled one,
and each option is repeatable.

- `--default-env NAME=VALUE` sets a variable that the user has not set. An empty value counts as not set. The value may
  hold letters, digits and `_ . / : , + @ % = -` only, because it becomes part of a script.
- `--unset-env NAME` removes a variable, so that a setting made for the host never reaches the program. From CMake it is
  `kataglyphis_install_linux_closure(LOADER UNSET_ENV <names>)`, for every program in `TARGETS`. `IMMUTABLE_HELPERS`
  keep the whole environment.

A name in both lists is refused, and so is a second default for one name. The launcher's own variables, such as `here`,
`PATH` and what Bash keeps readonly, such as `UID`, are refused too. A second run that asks for other lines than
the launcher has fails too: stage the program again instead. Without these options a launcher has no such line.

A Python app bundle does not take these options. Its Debian dependency scan accepts only the launcher lines it knows, and
its own entry scripts set the environment ([python-app-bundles.md](python-app-bundles.md)).

`tests/test-bundle-loader.sh` runs such launchers on both paths with a stand-in loader.
`tests/test-linux-closure-install.sh` does the same with a real glibc.

## GStreamer in a bundle

`linux/scripts/06-packaging/gstreamer-bundle.sh` takes GStreamer from the image, step by step. The parent page says
[which variables keep the host's GStreamer out](linux-build-basics.md#gstreamer-loads-from-the-package-alone).

| Step | What it does |
| --- | --- |
| `copy --dest DIR --plugin NAME...` | copies the named plugins; a missing one fails, a missing `--optional` one is only named |
| `scanner --dest DIR` | copies `gst-plugin-scanner`, or fails |
| `nss --plugins DIR --dest DIR` | copies NSS's modules when a plugin links NSS; a missing module fails |
| `env --root NAME --plugins DIR` | prints the lines for a `sh` launcher whose variable `NAME` holds the bundle's folder |
| `check --plugins DIR ELEMENT...` | asks the image's `gst-inspect-1.0` for each element, with those variables set; one that no bundled plugin provides fails |

The list of plugins stays in each program's repository, because it follows that program's pipelines. A new element goes into
the check's list and its plugin into the copy's, or the build fails.

**The scanner needs the bundle's libraries too.** Where `bundle-loader.sh` wraps the programs, it wraps the copied scanner as
well (AccelerANTgine's `CPackOptions.cmake`). A bundle that keeps its glibc beside the other libraries has no such launcher.
There, `scanner --loader lib/<loader>` also writes `gst-plugin-scanner-wrapper`. It starts the scanner with the bundle's loader
and libraries, from wherever the bundle lies.

**NSS goes beside `libnss3.so`, before the closure runs.** WebRTC encrypts its media with libsrtp, which Ubuntu builds against
NSS. NSS opens `libsoftokn3.so`, `libfreeblpriv3.so` and `libfreebl3.so` at run time and looks beside its own `libnss3.so`
first. No ELF names them, so the closure cannot know them. It has to see them in the bundle, because `libsoftokn3.so` needs
`libsqlite3.so.0`. Without the modules a stream connects and carries no media.

**Which registry.** `env --app ID` gives every installed copy a file of its own and overrides the caller's `GST_REGISTRY`.
`env --registry FILE` names one file under `$XDG_CACHE_HOME` and lets the caller's `GST_REGISTRY` win, as a service with a state
directory needs. `env --scanner FILE` names the bundled scanner and leaves the fork setting out. GStreamer creates the
registry's folder itself.

**A host's own settings do not count.** GStreamer reads `GST_PLUGIN_PATH_1_0`, `GST_PLUGIN_SCANNER_1_0` and
`GST_REGISTRY_1_0` before the plain names. So `env` unsets them first, and `GST_REGISTRY_FORK` too where the scanner travels.
A Python app bundle's launchers lack this line, because its Debian dependency scan does not know it.
