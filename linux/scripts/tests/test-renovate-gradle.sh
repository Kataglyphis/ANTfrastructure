#!/usr/bin/env bash
# Gradle build scripts and setup-dotnet's input, applied end to end: each form moves only its version, a variable refuses.
set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/renovate-fixtures.sh"

# _script_repo <name> <relative file>, script on stdin -> a committed checkout carrying it.
_script_repo() {
  local repo
  repo="$(_repo "$1")"
  mkdir -p "$(dirname "${repo}/$2")"
  cat > "${repo}/$2"
  _commit "${repo}"
  printf '%s' "${repo}"
}

# _planted <name> <manager> <file> <dep> <old> <new>, script on stdin: sets REPO to its checkout, REPORT to one update.
_planted() {
  REPO="$(_script_repo "$1" "$3")"
  : "${REPO:?a fixture repo came back empty}"
  REPORT="${WORK}/$1.json"
  _report "${REPORT}" "$2" "$3" "$4" "$5" "$6"
}

# _moves <name> <manager> <file> <dep> <old> <new> <expected file>, script on stdin: applies, and the file reads exactly so.
_moves() {
  _planted "$@"
  _run_apply_verdict "${REPO}" "${REPORT}" "$2" 0 "$1 applies"
  t_assert_eq "$7" "$(cat "${REPO}/$3")" "$1: only the version changed"
}

# _refuses <name> <manager> <file> <dep> <old> <new> <reason>, script on stdin: refused, checkout untouched.
_refuses() {
  _planted "$@"
  _parser_refuses "${REPO}" "${REPORT}" "$2" "$7" "$1 refuses" "$1: the refusal names why"
  t_assert_ok git -C "${REPO}" diff --quiet HEAD
}

t_case "a Kotlin DSL plugin version moves; the same id in a comment and a sibling plugin stay"
_moves kts-plugin gradle android/settings.gradle.kts com.android.application 9.4.1 9.5.0 "$(cat <<'KTS'
plugins {
    // id("com.android.application") version "9.4.1"
    id("com.android.application") version "9.5.0" apply false
    id("org.jetbrains.kotlin.android") version "9.4.1" apply false
}
KTS
)" <<'KTS'
plugins {
    // id("com.android.application") version "9.4.1"
    id("com.android.application") version "9.4.1" apply false
    id("org.jetbrains.kotlin.android") version "9.4.1" apply false
}
KTS

t_case "a Groovy DSL plugin version moves"
_moves groovy-plugin gradle settings.gradle org.jetbrains.kotlin.android 2.4.21 2.5.0 "$(cat <<'GROOVY'
plugins {
    id 'org.jetbrains.kotlin.android' version '2.5.0' apply false
}
GROOVY
)" <<'GROOVY'
plugins {
    id 'org.jetbrains.kotlin.android' version '2.4.21' apply false
}
GROOVY

t_case "a single-quoted coordinate moves only its version"
_moves groovy-classpath gradle android/build.gradle com.android.tools.build:gradle 9.4.1 9.5.0 "$(cat <<'GROOVY'
buildscript {
    dependencies {
        classpath 'com.android.tools.build:gradle:9.5.0'
    }
}
GROOVY
)" <<'GROOVY'
buildscript {
    dependencies {
        classpath 'com.android.tools.build:gradle:9.4.1'
    }
}
GROOVY

t_case "a parenthesised coordinate and a double-quoted one each move; a triple-quoted text stays"
_moves paren-classpath gradle plugin/build.gradle com.android.tools.build:gradle 9.4.1 9.5.0 "$(cat <<'GROOVY'
def note = """classpath("com.android.tools.build:gradle:9.4.1")"""
buildscript {
    dependencies { classpath("com.android.tools.build:gradle:9.5.0") }
}
GROOVY
)" <<'GROOVY'
def note = """classpath("com.android.tools.build:gradle:9.4.1")"""
buildscript {
    dependencies { classpath("com.android.tools.build:gradle:9.4.1") }
}
GROOVY
_moves test-dependency gradle plugin/build.gradle org.mockito:mockito-core 5.24.0 5.25.0 "$(cat <<'GROOVY'
dependencies {
    testImplementation "org.mockito:mockito-core:5.25.0"
    testImplementation "org.mockito:mockito-inline:5.24.0"
}
GROOVY
)" <<'GROOVY'
dependencies {
    testImplementation "org.mockito:mockito-core:5.24.0"
    testImplementation "org.mockito:mockito-inline:5.24.0"
}
GROOVY

t_case "a version held in a variable or a template is refused, never guessed"
_refuses plugin-variable gradle settings.gradle.kts org.jetbrains.kotlin.android 2.4.21 2.5.0 \
  "a line carrying no value" <<'KTS'
val kotlinVersion = "2.4.21"
plugins { id("org.jetbrains.kotlin.android") version kotlinVersion }
KTS
_refuses coordinate-template gradle build.gradle org.mockito:mockito-core 5.24.0 5.25.0 \
  "a line carrying no value" <<'GROOVY'
ext.mockito = '5.24.0'
dependencies { testImplementation "org.mockito:mockito-core:$mockito" }
GROOVY

t_case "a version catalog under the gradle manager has no locator, and says so"
_refuses version-catalog gradle gradle/libs.versions.toml org.mockito:mockito-core 5.24.0 5.25.0 \
  "no exact locator for manager 'gradle:not-a-build-script'" <<'TOML'
[libraries]
mockito = "org.mockito:mockito-core:5.24.0"
TOML

t_case "setup-dotnet's dotnet-version input is dotnet-sdk's declaration, quoted or not"
_moves dotnet-quoted github-actions .github/workflows/ci.yml dotnet-sdk 10.0.x 11.0.x "$(cat <<'YAML'
jobs:
  build:
    runs-on: windows-2025
    steps:
      - uses: actions/setup-dotnet@0f4a354dd5547a28c70b7853dbd95d5b67886e73 # v6.0.0
        with:
          dotnet-version: '11.0.x'
      - uses: actions/setup-node@v6
        with:
          dotnet-version: '10.0.x'
YAML
)" <<'YAML'
jobs:
  build:
    runs-on: windows-2025
    steps:
      - uses: actions/setup-dotnet@0f4a354dd5547a28c70b7853dbd95d5b67886e73 # v6.0.0
        with:
          dotnet-version: '10.0.x'
      - uses: actions/setup-node@v6
        with:
          dotnet-version: '10.0.x'
YAML
_moves dotnet-plain github-actions .github/workflows/ci.yml dotnet-sdk 10.0.x 11.0.x "$(cat <<'YAML'
jobs:
  build:
    steps:
      - name: .NET for WiX
        uses: actions/setup-dotnet@v6
        with:
          dotnet-version: 11.0.x
YAML
)" <<'YAML'
jobs:
  build:
    steps:
      - name: .NET for WiX
        uses: actions/setup-dotnet@v6
        with:
          dotnet-version: 10.0.x
YAML

t_summary
