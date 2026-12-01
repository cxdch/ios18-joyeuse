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
- iOS 18.7.12 root from the local IPSW (`tools/renegade/fetch_local.py`), no re-download.
- Root build without the jailbreak layer (`--no-jb`) and without bglrender (`--no-bglrender`). Both can be turned on later.

## Facts

Device (fastboot, read only, 2026-12-02):
- bootloader unlocked, variant `SM_ UFS`, hw-revision 10001.
- `userdata` 0x1A2CDD3000 (104.7 GiB), `super` 8 GiB, `logdump` 64 MiB, max-download-size 768 MiB.

Stock device tree (`boot.img` → `research/joyeuse/dtb/dtb`, not in git):
- model `Qualcomm Technologies, Inc. ATOLL-AB SoC`, compatible `qcom,cust-atoll`, msm-id `0x1bb 0x0`, board-id `0x0 0x0`, PMIC PM6150.
- Same bases as sweet (SM7150) and beryllium: GIC `0x17a00000`, UFS `0x1d84000`, PSHOLD `0xc264000`, IMEM `0x146aa000`, DWC3 `0xa600000`, QUSB2 `0x88e3000`.
- Splash framebuffer: `cont_splash_region@9c000000`, size `0x1700000`, 1080x2400 (as sweet).
- 8 cores: 6x A55, 2x A76 (as sweet).

Kernel board selection (xnu-11215, `bsd/dev/bergamota_board.h`):
- Chosen by the ADT root `compatible`. The default path is sweet (`xiaomi,sweet`). beryllium-only patches gate on `xiaomi,beryllium`.
- The joyeuse ADT has `xiaomi,joyeuse|xiaomi,sweet|qcom,sm7125`, so the sweet path runs. Hypothesis: joyeuse runs the sweet hardware path. Verify on the phone.
- Known differences: touch (FocalTech FT8756 on SPI in the miatoll reference, not sweet's controller), panel (ABL framebuffer only).
- Earlier host dmesg: the phone once came up as CDC-ECM (`cdc_ether`) on the iOS 16 build, with TX watchdog timeouts. USB networking has worked on this SoC; the TX timeouts matter for the livelog (M4).

Logs (base project):
- SWEETLOG ring: 4 MiB at the end of `userdata`. `tools/bergamota-log.py` decodes it. Checked on the backup: 3013339 bytes, flush #3767, no wrap, byte-identical to the old `sweetlog.txt`.
- Recovery is the only reader in the base project. It crashes this phone after `fastboot boot recovery.img`. Replace it.

Artifacts (outside git, in `../` of the repo):
- `../iPhone11,8_18.7.12_22H390_Restore.ipsw` (8.1 GB): the target IPSW.
- `../iPhone10,3_16.7.16_20H392_Restore.ipsw`: iOS 16 reference; the `d22ap` DeviceTree comes from here.
- `../lineage-22.2-miatoll.zip`: LineageOS 22.2 (Android 15). Android copy and vendor firmware source.
- `../backups/joyeuse-20261130/`: 15 partition files, SHA256 verified. No `super`, no `userdata`.

Research outputs (ignored by git, under `research/`):
- `research/ios18/ipsw/22H390__iPhone11,8/`: decrypted OS (7.5 GB), SystemOS (4.3 GB), AppOS (16 MB). Done.
- `research/ios18/`: root build (`root-build.log`, `ios18-root-full.img`, `.simg`).
- `research/joyeuse/dtb/dtb`: stock DTB. `research/joyeuse/joyeuse-hi-2x.adt`: joyeuse ADT.
- `research/ipsw-x/d22ap.adt`: iPhone X ADT (the `/product` node), from the X IPSW.
- `enxerto/out/enxerto-boot.img`: Enxerto with no payload (BOARD=joyeuse, CHARGER=0).

## State (2026-12-02)

- Running: root build (background, `sudo -E`, log `research/ios18/root-build.log`).
- Running: CI baseline `xnu.yml` on main, run 46662878741 (macOS-15, xnu-11215, BERGAMOTA config).
- Built: Enxerto joyeuse image (host tests 511/0). Joyeuse ADT (`--highmem --display-scale 2 --points 414x896 --identity d22ap`).
- Phone: not connected at the last check (no USB device, not in fastboot).

## Next

1. Root build finishes: check the log and the image. Then the tweaks.
2. CI finishes: download the `xnu-kernel` artifact into `xnu/out-main/`.
3. Phone in fastboot (Power + Volume Down, USB). WARN the user, then `fastboot boot enxerto/out/enxerto-boot.img` (RAM only, no flash).
4. Payload: kernel + joyeuse ADT + boot-args (`tools/mkpayload.py`), packed with Enxerto into a RAM-boot image. Another `fastboot boot` (warn first).
5. Livelog over USB once the kernel reaches USB (`tools/bergamota-usbnet.sh`, UDP 5140).

## Milestones

- M0 Repo, licenses, iOS 18.7.12 root from the local IPSW (Renegade on Linux, not verified upstream). Running.
- M1 xnu-11215 builds on macOS runners from this repo. Running (CI baseline).
- M2 Enxerto boots joyeuse (`fastboot boot`, RAM only): screen text, fastboot `oem log`. Needs the phone in fastboot.
- M3 xnu-11215 on SM7125: 8 cores (PSCI), GIC, timers, UFS root, early log on the framebuffer.
- M4 livelog over USB (DWC3 with the QUSB2 PHY fix from the base project).
- M5 launchd, backboardd, SpringBoard on the CPU.
- M6 Touch (FocalTech FT8756 on SPI), buttons, battery, storage writes, sleep and wake.
- M7 GPU, Adreno 618 (Mesa Turnip path). Metal layer later.

## Log

- 2026-12-02: repo created from Bergamota 11bca72 (commit 8876b2d), adapted in 93128f3. `targets.py`: `ios18` = 18.7.12 (22H390), `ios18-7-8` kept. `fetch_local.py` added. Dmgs decrypted from the local IPSW.
- 2026-12-02: root build started (`--no-jb --no-bglrender`).
- 2026-12-02: CI baseline run 46662878741 started on main.
- 2026-12-02: Enxerto `BOARD=joyeuse` (board.h, build.sh; default board is now joyeuse). Built with `CHARGER=0`, host tests 511/0.
- 2026-12-02: `tools/mkadt.py --board joyeuse` (compat `xiaomi,joyeuse|xiaomi,sweet|qcom,sm7125`, needs `--highmem`). ADT built with the iPhone X DeviceTree.
