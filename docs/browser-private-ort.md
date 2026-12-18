# A browser-private ORT in the census

Playwright's Firefox (`PLAYWRIGHT_FIREFOX_REVISION`) ships its own ORT,
`firefox/libonnxruntime.so`, built under `/builds/worker/fetches/onnxruntime`, and
`libxul.so`, which looks up `OrtGetApiBase`. Firefox loads that copy by path for its own
use. The census would call the one FOREIGN and the other UNREGISTERED, and no rebuild can
change either: they are Mozilla's bytes.

So `ort_census_contract` ([the guards](onnxruntime-single-source.md#the-guards)) registers them as a `foreign:` entry,
`playwright-firefox||foreign:/opt/ms-playwright/ort-foreign.sha256`. It has no name glob
and no G2 stamp. Its manifest pins each file by hash:

- `install-playwright-browsers.sh` writes the manifest right after it unpacks the zip it
  verified against `PLAYWRIGHT_FIREFOX_LINUX_{X64,ARM64}_SHA256`. It hashes every file named
  `libonnxruntime*` and every file that names the ORT ABI. The header is
  `# revision=<rev> zip=<sha>`.
- The census holds a registered path only at its manifest hash. Other bytes are `FOREIGN`,
  and a row the scan never met is `FOREIGN-STALE`.
- `ort_census_foreign_want` derives the header from `tool-pins.env` for the image's arch;
  a manifest that names another revision or zip is `FOREIGN`. The hashes therefore come
  from the pinned download and from nowhere else.
- Nothing may link against the copy: an importer whose `ld.so` order lands on it is
  `LINKED`. A `libxul.so` at any other path is still UNREGISTERED.

A Firefox bump moves `PLAYWRIGHT_FIREFOX_REVISION` and both zip checksums together
(`bump_tools.py` owns them). The manifest is rebuilt at install, so no hash is edited by
hand. `test-ort-census.sh` and `test-install-playwright-browsers.sh` hold the cases.

**Not covered:** which copy Firefox itself opens at run time (a `dlopen` by path), and a
file the census does not see as ORT. Without the manifest (riscv64, or a build that
skipped the step) nothing is registered, so the copy fails the census as before.
