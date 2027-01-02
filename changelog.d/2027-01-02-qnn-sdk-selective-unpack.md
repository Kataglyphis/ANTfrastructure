# 2027-01-02 — The media stage unpacks only our part of the QNN SDK

LiteRT and TVM each unpacked the whole Qualcomm SDK into `/tmp`, which is memory in the media stage:
15 GB for two copies, while the arm64 image reads about 1 GB of each. On a host with 40 GB for WSL
the swap filled up, and the build stood still until WSL was restarted
([what is unpacked](../docs/qnn-linux.md#only-our-part-is-unpacked)).
