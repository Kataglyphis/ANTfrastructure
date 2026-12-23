import gzip
import pathlib
import sys
import zipfile

import package_archive_fixture as fixture

root = pathlib.Path(sys.argv[1])
license_text = (root / "LICENSE").read_bytes()
fixture.write_zip(root / "app.zip", [("assets/NOTICES.Z", gzip.compress(b"app\n\n" + license_text)),
                             ("share/doc/app/LICENSE", license_text)])
fixture.write_tar(root / "app.tar.gz", [("app/LICENSE", (root / "tree/share/doc/app/LICENSE").read_bytes())])
with zipfile.ZipFile(root / "wrong.zip", "w") as archive:
    archive.writestr("share/doc/app/LICENSE", b"unrelated text")
    archive.writestr("assets/NOTICES.Z", b"bad compressed content")
with zipfile.ZipFile(root / "bad-gzip.zip", "w") as archive:
    archive.writestr("assets/NOTICES.Z", b"\x1f\x8b" + b"not-a-gzip-stream")
fixture.write_symlink_zip(root / "link.zip", "LICENSE", license_text)
crates = [("licenses/a%20%5Bx%5D/LICENSE", b"First crate\n"), ("licenses/NOTICE", b"Second crate\n"), ("licenses/one%401.0", b"Third crate\n")]
for name in ("app.msix", "encoded.zip"):
    fixture.write_zip(root / name, crates)
