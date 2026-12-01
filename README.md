# ios18-joyeuse

iOS 18.7.12 (22H390) userland of the iPhone XR (`iPhone11,8`) on the Xiaomi Redmi Note 9 Pro
(codename `joyeuse`, miatoll family, Qualcomm SM7125 / Snapdragon 720G, Adreno 618).

> **Experimental, work in progress.** Nothing boots on joyeuse yet. The bring-up installs into `userdata`
> and erases Android's data. Apple's security model is mostly switched off, so do not put personal data on it.

## Plan

- **Enxerto**: bootloader in the `boot` partition. It loads the kernel, turns on the MMU and hands over the device tree.
- **Heartwood**: Apple's XNU (xnu-11215, the iOS 18 generation) plus our SM7125 patches in `xnu/` (APSL-2.0).
- **Renegade**: rewrites the arm64e binaries and the dyld shared cache for CPUs without pointer authentication.
  The Cortex-A76/A55 of SM7125 have none.
- **Root**: the iOS 18.7.12 XR root image in `userdata`. No GPT changes.
- First boots render on the CPU. The Adreno 618 GPU comes later.
- Logs: livelog over USB (CDC-ECM, UDP 5140) and a persistent log ring read through Enxerto's fastboot. No recovery image.

The current state and the next step are in [NOTES.md](NOTES.md).

## Base and references

Based on [ry-diffusion/Bergamota](https://github.com/ry-diffusion/Bergamota) (MIT), a fork of
[dipa-studio/ios-sweet](https://github.com/dipa-studio/ios-sweet) (MIT). The snapshot is commit `11bca72`.
Upstream's README and engineering log are kept in `docs/upstream/`.
Hardware facts were checked against [olaffx/ios-miatoll](https://github.com/olaffx/ios-miatoll) and
[qdizax-w/hakios-sm7125](https://github.com/qdizax-w/hakios-sm7125). No code was copied from them.
Thanks to Moizes Sousa and the Bergamota contributors, and to dipa-studio.

## You need

- Redmi Note 9 Pro (`joyeuse`) with an unlocked bootloader.
- Your own iPhone XR iOS 18.7.12 IPSW (`iPhone11,8_18.7.12_22H390_Restore.ipsw`). It is not in this repository.
- A Linux host with fastboot, adb, python3, mkbootimg, an aarch64 cross gcc, `ipsw`, `apfs-fuse`, the hfsplus tools and sudo.
- GitHub CLI (`gh`) for the XNU build on GitHub's macOS runners.

Licenses: MIT for everything except `xnu/` (APSL-2.0). See [LICENSE](LICENSE), [xnu/LICENSE](xnu/LICENSE) and [NOTICE](NOTICE).
