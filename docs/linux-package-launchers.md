<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux package launchers

Part of [Linux packages that run outside the image](linux-build-basics.md#linux-packages-that-run-outside-the-image).
That page explains the ELF closure walker and why glibc travels. This one owns the list of glibc's libraries and what a
launcher does to the program's environment.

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

A name in both lists is refused, and so is `here`, the launcher's own variable. A second run that asks for other lines than
the launcher has fails too: stage the program again instead. Without these options a launcher has no such line.

A Python app bundle does not take these options. Its Debian dependency scan accepts only the launcher lines it knows, and
its own entry scripts set the environment ([python-app-bundles.md](python-app-bundles.md)).

`tests/test-bundle-loader.sh` runs such launchers on both paths with a stand-in loader.
`tests/test-linux-closure-install.sh` does the same with a real glibc.
