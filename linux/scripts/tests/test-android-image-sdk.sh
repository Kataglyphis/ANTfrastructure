#!/usr/bin/env bash
# shared/native/android/image-sdk.gradle in a real Gradle build; a stand-in `android` extension takes the Android plugin's place, so no SDK is needed.
set -u
# test-tier: integration
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS_DIR}/test-harness.sh"
{ read -r HUB; read -r WORK; } < <(t_suite_init)
# A tool cache outside TMPDIR: Gradle's helper process may still write there when the suite ends.
export GRADLE_USER_HOME="${XDG_CACHE_HOME:-${HOME}/.cache}/kataglyphis/gradle"
t_skip_unless "gradle, and the JDK it runs on" gradle --version

# The hub in a folder of its own, so that a case can take a pin away.
SCRIPT=shared/native/android/image-sdk.gradle
PINS=linux/scripts/01-core/versions.env
for _file in "${SCRIPT}" "${PINS}"; do
  mkdir -p "${WORK}/hub/$(dirname "${_file}")"
  cp "${HUB}/${_file}" "${WORK}/hub/${_file}"
done

mkdir -p "${WORK}/app/app" "${WORK}/app/plugin" "${WORK}/app/tool"
printf 'include(":app", ":plugin", ":tool")\n' > "${WORK}/app/settings.gradle.kts"
# An app's root build: the script first, then the line that evaluates :app before the other modules.
cat > "${WORK}/app/build.gradle.kts" <<GRADLE
apply(from = "../hub/${SCRIPT}")
subprojects { project.evaluationDependsOn(":app") }
val abi = rootProject.extra["kataglyphisAbi"] as String
tasks.register("show") { doLast { println("abi=\$abi") } }
GRADLE

# module <name> <path of its CMakeLists.txt, or null>: an Android module that asks for SDK parts of its own, as a published plugin does.
module() {
  cat > "${WORK}/app/$1/build.gradle" <<GRADLE
class Cmake { def path = $2; def version = 'own' }
class NativeBuild { def cmake = new Cmake() }
class Android {
    def compileSdk = 'own'
    def buildToolsVersion = 'own'
    def ndkVersion = 'own'
    def externalNativeBuild = new NativeBuild()
    void compileSdkVersion(int level) { compileSdk = level }
}
def android = new Android()
extensions.add('android', android)
def named = rootProject.ext.kataglyphisCmake
tasks.register('show') {
    doLast { println "$1=\${android.compileSdk} \${android.buildToolsVersion} \${android.ndkVersion} \${android.externalNativeBuild.cmake.version}, reads \${named}" }
}
GRADLE
}
module app null
module plugin "'CMakeLists.txt'"
printf "tasks.register('show') { doLast { println 'tool=untouched' } }\n" > "${WORK}/app/tool/build.gradle"

unset ANDROID_EXTRA_COMPILE_SDK ANDROID_EXTRA_BUILD_TOOLS ANDROID_NDK_VERSION ANDROID_CMAKE_VERSION ANDROID_TARGET_ABI
# show [NAME=value...]: what the modules hold once Gradle has configured them with these variables set.
show() {
  (cd "${WORK}/app" && env "$@" gradle --no-daemon --offline --quiet --console=plain show 2>&1 | tr -d '\r')
}
_pin() { sed -n "s/^$1=//p" "${WORK}/hub/${PINS}"; }

t_case "in the image its variables decide, for the app and for every plugin"
_out="$(show ANDROID_EXTRA_COMPILE_SDK=41.0 ANDROID_EXTRA_BUILD_TOOLS=41.0.1 ANDROID_NDK_VERSION=31.0.1 ANDROID_CMAKE_VERSION=5.0.2 ANDROID_TARGET_ABI=x86_64)"
t_assert_contains "${_out}" "abi=x86_64" "a Kotlin build script reads the ABI as a String"
t_assert_contains "${_out}" "app=41 41.0.1 31.0.1 own, reads 5.0.2" "a module without a CMake build"
t_assert_contains "${_out}" "plugin=41 41.0.1 31.0.1 5.0.2, reads 5.0.2" "a module with a CMake build"
t_assert_contains "${_out}" "tool=untouched" "a module without the Android plugin"

t_case "outside the image the hub's own pins stand in"
_out="$(show)"
_api="$(_pin ANDROID_EXTRA_COMPILE_SDK)"
t_assert_contains "${_out}" "abi=$(_pin ANDROID_TARGET_ABI)"
t_assert_contains "${_out}" "plugin=${_api%%.*} $(_pin ANDROID_EXTRA_BUILD_TOOLS) $(_pin ANDROID_NDK_VERSION) $(_pin ANDROID_CMAKE_VERSION),"

t_case "a version that neither the image nor the hub names stops the build and says which"
sed -i '/^ANDROID_NDK_VERSION=/d' "${WORK}/hub/${PINS}"
t_assert_contains "$(show)" "image-sdk.gradle: ANDROID_NDK_VERSION is neither in the environment nor in"

t_summary
