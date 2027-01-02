# 2027-01-01 — The foreign SDK stages no longer build the x86_64 Vulkan SDK

LunarG's tarball ships the finished x86_64 SDK, and every foreign lane built it a second time from
source: 3480 s of the arm64 SDK stage. `./vulkansdk` now runs with `--skip-building`, and the stage
builds only slang's generators and DXC's two tblgens for the host. With 6 CPUs and no
cache, slang's generators took 570 s, because `slang-bootstrap` is the whole compiler
([the host SDK](../docs/vulkan-foreign-arch-sdk.md#the-host-sdk-comes-from-the-tarball)).
