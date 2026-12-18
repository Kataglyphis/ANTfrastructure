# Runtime smoke failures after the add-on split

The symptoms below come from the runtime smoke of a `:latest` whose Android and ESP stacks moved to add-ons, and from a Vulkan SDK or Firefox bump.

## `ADVERTISES VULKAN_VERSION=1.4.363.1 but actually has 1.4.363`

**Symptom.** SHIPPED-TRUTH A fails on every arch after a Vulkan SDK bump to a revision past `.0`. **Cause.** The loader and the header report major.minor.patch only, and the row accepted only `<have>.0`. **Fix.** The row compares the first three parts, and `VULKAN_SDK_DIR` requires exactly `/opt/vulkan/<VULKAN_VERSION>` ([advertised version keys](cross-build-verification.md#advertised-version-keys-advert-keys)).

## `ARCH-PARITY: android missing on amd64 and NOT in the documented exception list`

**Symptom.** `:latest` fails ARCH-PARITY for `android` and `android-sdk` on amd64. **Cause.** The parity table still listed the prefixes the Android stack took to `:latest-android`. **Fix.** They left the table; the add-on's smoke asserts them ([the Android add-on](addon-images.md#the-android-add-on-latest-android)).

## `CONSUMER CONTRACT esp32 (amd64): the image reports "none"`

**Symptom.** `:latest` fails the `esp32` contract row on amd64. **Cause.** The ESP stack moved to `:latest-esp`, and the row had no payload-off handling. **Fix.** The row skips an image with no `/opt/esp32`, as the Android rows do, and `esp-smoke` judges it in the add-on ([payload-off rows](consumer-image-contract.md#per-arch-exemptions)).

## `ORT census: FOREIGN /opt/ms-playwright/firefox-<rev>/firefox/libonnxruntime.so`

**Symptom.** The census fails Firefox's `libonnxruntime.so` as FOREIGN and `libxul.so` as UNREGISTERED. **Cause.** Playwright's Firefox ships its own ORT. **Fix.** The census contract registers it as a browser-private ORT, pinned by the hashes the verified zip yields ([a browser-private ORT](browser-private-ort.md)). A FOREIGN line that names the manifest means the image's Firefox is not the pinned revision.
