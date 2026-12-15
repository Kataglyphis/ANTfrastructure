# PEs MSVC's link.exe linked that the chain does not build, by origin; Get-RichHeaderFinding fails every other one.
# See docs/windows-cross-builds.md § The image-wide Rich-header gate
@{
    Prebuilt = @(
        @{ Path = 'C:\Boot\*'; Origin = 'Windows Server Core base image' }
        @{ Path = 'C:\inetpub\*'; Origin = 'Windows Server Core base image' }
        @{ Path = 'C:\Program Files\*'; Origin = 'vendor installers: Visual Studio Build Tools, Windows SDK, .NET, PowerShell, Git, CUDA, cuDNN' }
        @{ Path = 'C:\Program Files (x86)\*'; Origin = 'vendor installers: Visual Studio Build Tools, Windows SDK, .NET' }
        @{ Path = 'C:\ProgramData\*'; Origin = 'installer package caches and scoop global apps' }
        @{ Path = 'C:\Users\All Users\*'; Origin = 'the ProgramData junction' }
        @{ Path = 'C:\Users\ContainerAdministrator\scoop\*'; Origin = 'scoop apps, pinned in scoop-pins.json' }
        @{ Path = 'C:\Users\ContainerAdministrator\.rustup\*'; Origin = 'rustup toolchains' }
        @{ Path = 'C:\Users\ContainerAdministrator\.cargo\bin\cargo*.exe'; Origin = 'rustup proxies' }
        @{ Path = 'C:\Users\ContainerAdministrator\.cargo\bin\clippy-driver.exe'; Origin = 'rustup proxy' }
        @{ Path = 'C:\Users\ContainerAdministrator\.cargo\bin\rls.exe'; Origin = 'rustup proxy' }
        @{ Path = 'C:\Users\ContainerAdministrator\.cargo\bin\rust*.exe'; Origin = 'rustup proxies' }
        @{ Path = 'C:\Users\ContainerAdministrator\.cargo\bin\sccache.exe'; Origin = 'the sccache release zip (SCCACHE_WINDOWS_ZIP_SHA256), built by its own repository' }
        @{ Path = 'C:\nsis\*'; Origin = 'NSIS release' }
        @{ Path = 'C:\WiX\*'; Origin = 'WiX release' }
        @{ Path = 'C:\vcpkg\vcpkg.exe'; Origin = 'vcpkg tool release' }
        @{ Path = 'C:\vcpkg\scripts\*'; Origin = 'vcpkg tool release' }
        @{ Path = 'C:\vulkan-loader\*'; Origin = 'LunarG Vulkan runtime zip' }
        @{ Path = 'C:\runtime\vulkan-layers\VkLayer_khronos_validation.dll'; Origin = 'the LunarG SDK copy; arm64 builds it'; Arch = 'amd64' }
        @{ Path = 'C:\runtime\lavapipe\*'; Origin = 'mmozeiko/build-mesa lavapipe zip and the LunarG loader' }
        @{ Path = 'C:\opt\openssl-arm64\*'; Origin = 'the arm64 OpenSSL installer' }
        @{ Path = 'C:\runtime\bin\libcrypto-4-x64.dll'; Origin = 'scoop OpenSSL, staged beside gstdtls.dll' }
        @{ Path = 'C:\runtime\bin\libssl-4-x64.dll'; Origin = 'scoop OpenSSL, staged beside gstdtls.dll' }
        @{ Path = 'C:\TheRock\*'; Origin = 'AMD TheRock ROCm tarball' }
        @{ Path = 'C:\runtime\lib\onnxruntime-ep-amdgpu\*'; Origin = 'AMD HIP runtime from the TheRock tarball' }
        @{ Path = 'C:\runtime\cuda-runtime\*'; Origin = 'CUDA runtime redistributables' }
        @{ Path = 'C:\tensorrt\*'; Origin = 'TensorRT zip' }
        @{ Path = 'C:\runtime\opt\llama.cpp-*\llama-connect.exe'; Origin = 'upstream llama.cpp release zip' }
        @{ Path = 'C:\runtime\opt\llama.cpp-vulkan\ggml-vulkan.dll'; Origin = 'upstream llama.cpp Vulkan release zip' }
        @{ Path = 'C:\opt\flet-client\windows\flutter_windows.dll'; Origin = 'Flutter engine artifact' }
        @{ Path = 'C:\runtime\*\Qnn*.dll'; Origin = 'Qualcomm QNN SDK' }
        @{ Path = 'C:\runtime\*\Qairt*.dll'; Origin = 'Qualcomm QNN SDK' }
        @{ Path = 'C:\runtime\*\Genie*.dll'; Origin = 'Qualcomm QNN SDK' }
        @{ Path = 'C:\runtime\*\HtpPrepare.dll'; Origin = 'Qualcomm QNN SDK' }
        @{ Path = 'C:\runtime\*\SNPE.dll'; Origin = 'Qualcomm QNN SDK' }
        @{ Path = '*\DirectML.dll'; Origin = 'DirectML redistributable'; InOwnWheel = $true }
        @{ Path = '*\D3D12Core.dll'; Origin = 'DirectX Agility SDK'; InOwnWheel = $true }
        @{ Path = '*\dxcompiler.dll'; Origin = 'DirectXShaderCompiler release'; InOwnWheel = $true }
        @{ Path = '*\dxil.dll'; Origin = 'DirectXShaderCompiler release'; InOwnWheel = $true }
        @{ Path = '*\vcruntime140.dll'; Origin = 'MSVC runtime redistributable'; InOwnWheel = $true }
        @{ Path = '*\vcruntime140_1.dll'; Origin = 'MSVC runtime redistributable'; InOwnWheel = $true }
        @{ Path = '*\msvcp140*.dll'; Origin = 'MSVC runtime redistributable'; InOwnWheel = $true }
        @{ Path = 'C:\temp\cpython\PCbuild\*\libcrypto-3.dll'; Origin = 'cpython-bin-deps prebuilt OpenSSL' }
        @{ Path = 'C:\temp\cpython\PCbuild\*\libssl-3.dll'; Origin = 'cpython-bin-deps prebuilt OpenSSL' }
        @{ Path = 'C:\temp\cpython\PCbuild\*\libffi-8.dll'; Origin = 'cpython-bin-deps prebuilt libffi' }
        @{ Path = 'C:\temp\cpython\PCbuild\*\tcl9*.dll'; Origin = 'cpython-bin-deps prebuilt Tcl/Tk' }
        @{ Path = 'C:\python-freethreaded\DLLs\libcrypto-3.dll'; Origin = 'cpython-bin-deps prebuilt OpenSSL' }
        @{ Path = 'C:\python-freethreaded\DLLs\libssl-3.dll'; Origin = 'cpython-bin-deps prebuilt OpenSSL' }
        @{ Path = 'C:\python-freethreaded\DLLs\libffi-8.dll'; Origin = 'cpython-bin-deps prebuilt libffi' }
        @{ Path = '*\Scripts\*.exe'; Origin = 'console-script launchers and tool binaries from PyPI wheels' }
        @{ Path = '*\site-packages\*'; Origin = 'PyPI and vendor index wheels; a wheel the chain built never matches' }
    )
}
