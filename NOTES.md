# NOTES: ios18-joyeuse

Read this first. Update the handoff after each milestone (see AGENTS.md).

## Goal

iOS 18.7.12 (22H390) userland of the iPhone XR on the Redmi Note 9 Pro (joyeuse, SM7125).
First UI milestone: SpringBoard on the CPU. GPU (Adreno 618) comes later.

## Decisions (2026-12-02)

- Base: Bergamota snapshot 11bca72 (iOS 18, xnu-11215). The iOS 16 path is not used: its kernel (xnu-8796) cannot run iOS 18.
- Repo: public, `cxdch/ios18-joyeuse`. MIT, with `xnu/` under APSL-2.0 (the upstream split).
- Android is not needed. The iOS root goes into `userdata`. No `super` backup: the LineageOS archive is the Android copy.
- CPU rendering first. The screen is ABL's framebuffer. No display driver at the start.
- fastboot: warn the user before each command. Ask first before anything that erases data (`userdata`, `boot`).

## Facts

Device (fastboot, read only, 2026-12-02):
- bootloader unlocked, variant `SM_ UFS`, hw-revision 10001.
- `userdata` 0x1A2CDD3000 (104.7 GiB), `super` 8 GiB, `logdump` 64 MiB, max-download-size 768 MiB.
- Phone was in fastboot with a re-enumeration loop (dmesg). `getvar all` once failed mid-read.

Stock device tree (from `boot.img`, `research/joyeuse/dtb/dtb`, not in git):
- model `Qualcomm Technologies, Inc. ATOLL-AB SoC`, compatible `qcom,cust-atoll`, msm-name ATOLL-AB.
- msm-id `0x1bb 0x0`, board-id `0x0 0x0`, PMIC PM6150. One blob in the header-v2 dtb section.

Logs (base project):
- SWEETLOG ring: 4 MiB at the end of `userdata`. `tools/bergamota-log.py` decodes it. Checked on the backup: 3013339 bytes, flush #3767, no wrap. The decode is byte-identical to the old `sweetlog.txt`.
- Recovery is the only reader in the base project. It crashes this phone after `fastboot boot recovery.img`. Replace it.

Artifacts (outside git, in `../` of the repo):
- `../iPhone11,8_18.7.12_22H390_Restore.ipsw` (8.1 GB): the target IPSW.
- `../iPhone10,3_16.7.16_20H392_Restore.ipsw`: iOS 16 reference only.
- `../lineage-22.2-miatoll.zip`: LineageOS 22.2 (Android 15). Android recovery copy and vendor firmware source.
- `../backups/joyeuse-20261130/`: 15 partition files, SHA256 verified. No `super`, no `userdata`.
- `research/ios18/`: the Renegade target directory (decrypted dmgs, root image). Ignored by git.

## Next

1. M0: `tools/renegade/fetch_local.py` decrypts the target dmgs (running, log `research/ios18/fetch-local.log`). Then `renegade root --check`, then the full root build (`sudo -E`).
2. M1: CI baseline. Run `xnu.yml` from this repo on the macOS runner (BERGAMOTA config, xnu-11215).
3. M2: Enxerto board and XNU machine config for joyeuse, from the stock DT.

## Milestones

- M0 Repo, licenses, iOS 18.7.12 root from the local IPSW (Renegade on Linux, unverified upstream).
- M1 xnu-11215 builds on macOS runners from this repo.
- M2 Enxerto boots joyeuse (`fastboot boot`, RAM only): framebuffer text, fastboot `oem log`. First fastboot step: warn first.
- M3 xnu-11215 on SM7125: 8 cores (PSCI), GIC, timers, UFS root, early log on the framebuffer.
- M4 livelog over USB (DWC3 with the QUSB2 PHY fix from the base project).
- M5 launchd, backboardd, SpringBoard on the CPU.
- M6 Touch (focaltech), buttons, battery, storage writes, sleep and wake.
- M7 GPU, Adreno 618 (Mesa Turnip path). Metal layer later.

## Log

- 2026-12-02: repo created from Bergamota 11bca72 (commit 8876b2d). `targets.py`: `ios18` = 18.7.12 (22H390), `ios18-7-8` kept. Added `tools/renegade/fetch_local.py`. Decrypt from the local IPSW started (background).
