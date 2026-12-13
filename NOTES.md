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
- fastboot: warn the user before each command. Ask first before anything that erases data (`userdata`, `boot`, erase).
- iOS 18.7.12 root from the local IPSW (`tools/renegade/fetch_local.py`), no re-download.
- Root build without the jailbreak layer (`--no-jb`) and without bglrender (`--no-bglrender`). Both can be turned on later.

## Facts

Device (fastboot, read only, 2026-12-02):
- bootloader unlocked, variant `SM_ UFS`, hw-revision 10001, product `joyeuse` (answered by ABL).
- `userdata` 0x1A2CDD3000 (104.7 GiB), `super` 8 GiB, `logdump` 64 MiB, max-download-size 768 MiB.

Stock device tree (`boot.img` → `research/joyeuse/dtb/dtb`, not in git):
- model `Qualcomm Technologies, Inc. ATOLL-AB SoC`, compatible `qcom,cust-atoll`, msm-id `0x1bb 0x0`, board-id `0x0 0x0`, PMIC PM6150.
- Bases: GIC `0x17a00000`, UFS `0x1d84000`, PSHOLD `0xc264000`, IMEM `0x146aa000`, GCC `0x100000` (`qcom,gcc@100000`), DWC3 `0xa600000`, QUSB2 `0x88e3000`.
- Splash framebuffer: `cont_splash_region@9c000000`, size `0x1700000`, 1080x2400 (as sweet).
- 8 cores: 6x A55, 2x A76 (as sweet).

USB, fact or assumption:
- Fact: DWC3 `usb-phy` is `qusb_phy0` = `qusb@88e3000`, with its init sequence in the stock DT.
- Fact in code: Enxerto `usb_power.c` and `usb_dwc3.c` used `0x88e2000` (the SDM845 value). For `BOARD_JOYEUSE` they now use `0x88e3000` and the joyeuse init sequence. Effect on the phone not yet seen.
- Fact in code: kernel patch `0072-bergamota-usb-probe.patch` uses `QUSB2_PA 0x088e2000`. NOT fixed yet. Livelog depends on it.
- Assumption: GCC `QUSB2PHY_PRIM_BCR` at `0x12000` on SM7125 (the SDM845 offset). Not checked against the SM7125 reset table.

Kernel board selection (xnu-11215, `bsd/dev/bergamota_board.h`):
- Chosen by the ADT root `compatible`. The default path is sweet (`xiaomi,sweet`). beryllium-only patches gate on `xiaomi,beryllium`.
- The joyeuse ADT has `xiaomi,joyeuse|xiaomi,sweet|qcom,sm7125`, so the sweet path runs. Hypothesis: joyeuse runs the sweet hardware path. Verify on the phone.
- Known differences: touch (FocalTech FT8756 on SPI in the miatoll reference, not sweet's controller), panel (ABL framebuffer only).
- Earlier host dmesg: the phone once came up as CDC-ECM (`cdc_ether`) on the iOS 16 build, with TX watchdog timeouts. The TX timeouts matter for the livelog (M4).

Logs (base project):
- SWEETLOG ring: 4 MiB at the end of `userdata`. `tools/bergamota-log.py` decodes it. Checked on the backup: 3013339 bytes, flush #3767, no wrap, byte-identical to the old `sweetlog.txt`.
- Recovery is the only reader in the base project. It crashes this phone after `fastboot boot recovery.img`. Replace it.

Artifacts (outside git, in `../` of the repo):
- `../iPhone11,8_18.7.12_22H390_Restore.ipsw` (8.1 GB): the target IPSW.
- `../iPhone10,3_16.7.16_20H392_Restore.ipsw`: iOS 16 reference; the `d22ap` DeviceTree comes from here.
- `../lineage-22.2-miatoll.zip`: LineageOS 22.2 (Android 15). Android copy and vendor firmware source.
- `../backups/joyeuse-20261130/`: 15 partition files, SHA256 verified. No `super`, no `userdata`.

Research outputs (ignored by git, under `research/`, and `xnu/out-*/`):
- `research/ios18/ipsw/22H390__iPhone11,8/`: decrypted OS (7.5 GB), SystemOS (4.3 GB), AppOS (16 MB). Done.
- `research/ios18/`: root build (`root-build.log`, `ios18-root-full.img`, `.simg`). Running.
- `research/joyeuse/dtb/dtb`: stock DTB. `research/joyeuse/joyeuse-hi-2x.adt`: joyeuse ADT.
- `research/joyeuse/payload.bin`: kernel + joyeuse ADT + boot args (`tools/mkpayload.py`).
- `research/ipsw-x/d22ap.adt`: iPhone X ADT (the `/product` node), from the X IPSW.
- `xnu/out-main/kernel.development.bergamota`: CI run 46662878741 artifact `xnu-kernel` (xnu-11215, BERGAMOTA, DEVELOPMENT).
- `enxerto/out/enxerto-boot.img`: Enxerto with the payload (BOARD=joyeuse, CHARGER=0). `enxerto/out/enxerto-boot-bootlog.img`: Enxerto with the on-screen log (BOOTLOG=1), no payload.

## Boot log

1. 2026-12-02, Enxerto without payload (`BOARD=joyeuse CHARGER=0`): ABL ran it (`fastboot boot` OKAY). Photo: the Bergamota fastboot screen is drawn on joyeuse, so the framebuffer works. Status "STARTING", "entered via: no payload". USB dropped. The phone came back as 18d1:d00d and answered `product=joyeuse`, `variant=SM_ UFS`: that was ABL, because Enxerto's product name was `beryllium` (fixed with `-DFB_PRODUCT`). The screen says "Hold Power + Volume Down for the bootloader" (back to ABL).
2. 2026-12-02, Enxerto + kernel payload (kernel from CI run 46662878741, joyeuse ADT, cmdline `debug=0xc serial=3 cpus=8 keepsyms=1 -noprogress bergamotafb_scale=2 bergamotafb_hz=30 bergamotaarm64e=1`, no root args): `fastboot boot` OKAY (19.2 MB). Photo: Enxerto's splash stays ("BERGAMOTA, iOS 18 / REDMI NOTE 10 PRO, STARTING IOS"; the label is the sweet text, fixed later). A small white 64x32 block sits in the bottom-left corner of the portrait screen: the kernel's first stage (`start.s`, MMU off). No early-console text and no further change, so the kernel stops after `start.s` stage 0 (not yet located).

## State (2026-12-02)

- Done: CI baseline run 46662878741 (success). Kernel artifact downloaded (not committed).
- Done: boot test 1 (Enxerto, screen works) and boot test 2 (Enxerto + kernel payload, `fastboot boot` OK). Test 2 result: the kernel's stage-0 block shows, then nothing (location of the stop: unknown). Kernel progress bands are in progress (CI run 46669692984).
- Running: root build (`sudo -E renegade root --no-jb --no-bglrender`), in the dyld shared cache stage at the last check.
- Not verified: Enxerto USB fastboot after the QUSB2 fix, kernel USB, touch, storage.
- Phone: in ABL fastboot at the last check (product `joyeuse`). Boot test 2 may have moved it on.

## Next

1. Photo of the screen after boot test 2: what the kernel shows, or where it stops.
2. Kernel USB probe for joyeuse: QUSB2 base `0x88e3000`, as a new patch after `0072`, gated on `bergamota_board_is("xiaomi,joyeuse")`. Needed for livelog (M4).
3. Root build finishes: check the log and the image. Flashing `userdata` is destructive: ASK first.
4. Enxerto `oem log` (read the SWEETLOG ring from UFS without recovery). Later.

## Milestones

- M0 Repo, licenses, iOS 18.7.12 root from the local IPSW (Renegade on Linux, not verified upstream). Running.
- M1 xnu-11215 builds on macOS runners from this repo. Done: run 46662878741, success.
- M2 Enxerto boots joyeuse and draws the screen. Done (boot test 1). Enxerto USB fastboot: open.
- M3 xnu-11215 early boot on SM7125 with the joyeuse ADT. Boot test 2 done, result pending.
- M4 livelog over USB (QUSB2 `0x88e3000` in the kernel and Enxerto).
- M5 launchd, backboardd, SpringBoard on the CPU.
- M6 Touch (FocalTech FT8756 on SPI), buttons, battery, storage writes, sleep and wake.
- M7 GPU, Adreno 618 (Mesa Turnip path). Metal layer later.

## Log

- 2026-12-02: repo created from Bergamota 11bca72 (commit 8876b2d), adapted in 93128f3. `targets.py`: `ios18` = 18.7.12 (22H390), `ios18-7-8` kept. `fetch_local.py` added. Dmgs decrypted from the local IPSW.
- 2026-12-02: root build started (`--no-jb --no-bglrender`).
- 2026-12-02: CI baseline run 46662878741 on main: success.
- 2026-12-02: Enxerto `BOARD=joyeuse` (board.h, build.sh; default board is now joyeuse). Host tests 511/0.
- 2026-12-02: `tools/mkadt.py --board joyeuse` (compat `xiaomi,joyeuse|xiaomi,sweet|qcom,sm7125`, needs `--highmem`). ADT built with the iPhone X DeviceTree.
- 2026-12-02: boot test 1: Enxerto on joyeuse, screen OK, USB not up.
- 2026-12-02: Enxerto QUSB2 base and init sequence for `BOARD_JOYEUSE` (usb_power.c, usb_dwc3.c); `FB_PRODUCT` joyeuse in build.sh. Commit: see `git log`.
- 2026-12-02: boot test 2: Enxerto + kernel payload, `fastboot boot` OK. Photo: white stage-0 block seen, no further output.
- 2026-12-02: kernel progress bands added to xnu patch 0010: red block (x=64) in `start.s` after the bootstrap tables (MMU off), green block (x=128) at `arm_init` entry. Enxerto label `REDMI NOTE 9 PRO`. CI run 46669692984 (kernel) started; commit "Kernel bring-up markers for joyeuse".
- 2026-12-02: root build (`--no-jb --no-bglrender`) finished all stages but `verify` failed: `FAIL exists /bin/sh` (the image had no dash). `/bin/sh` comes from the prebuilt SSH set of `berga-tools`. `renegade fetch-tools` without a token hits the GitHub API rate limit (HTTP 403), so the zip was downloaded with `gh release download berga-tools-v3 -R ry-diffusion/Bergamota` and installed with `fetch-tools --zip`. Installed: `ssh` (dash, toybox, dropbear). Absent: `bergamotanet` (on-device tools: appreg, posterboard, bluetooth, wallpaper will be skipped). Resumed with `renegade root --no-jb --no-bglrender --stages tweaks,seal,verify,simg` (log `research/ios18/root-build-2.log`, PID 918691).
- 2026-12-02: resume #2 failed again: `FAIL exists /bin/sh`, because the ssh feature does not search the `fetch-tools` cache (only `bergamotanet` and `bergamota-gl`). Fix: `dash`, `dropbear`, `toybox` copied to `research/ssh-build/out/` (the path `tools/renegade/root_tweaks18.py` reads). Resume #3 started (log `research/ios18/root-build-3.log`, PID 977849).
- 2026-12-02: resume #3: ssh feature still skipped, now for the key: `mac_user_pubkey()` (root_tweaks18.py) reads `~/.ssh/id_ed25519.pub` or the first `~/.ssh/*.pub` of SUDO_USER. There was none. Created `~/.ssh/joyeuse_ed25519` (ed25519, no passphrase, comment `joyeuse-ios18`) for the phone's root SSH. Private key stays in `~/.ssh`, never in git. Existing `~/.ssh/authorized_keys` and `known_hosts` untouched. Resume #4 started (log `research/ios18/root-build-4.log`, PID 979916).
- 2026-12-02: CI for `bb8baf8` ran twice: a push run (`46669682056`, cancelled) and a manual `workflow_dispatch` (`46669692984`, job cancelled, no logs, so the compile result of the markers is still unknown). The workflow's `cancel-in-progress` makes a manual dispatch on a commit that also pushes cancel the push run. Rule: one trigger per commit (push only).
- 2026-12-02: CI run `46748230565` (USB commit) failed in 3 minutes at patch apply, not at compile: `zz-bergamota-0012 ... our patch does not apply` (`bergamota_early.h`). Cause: the marker commit had changed `bergamota_early.h/.c` and `start.s` in patch 0010, which later patches 0011, 0012, 0195 also edit. Read the log with `gh run view --job <id> --log-failed`. Rule: a patch in the series must not touch lines that later patches use as context.
- 2026-12-02: patch 0010 restored to the series version; the only marker left is green (x=128) inline in `arm_init` (C block, no new functions or headers). Red marker in `start.s` dropped. CI run `46751060292` (push) started. The USB edits (`0072`, `0109`) are in the same series and will be checked by the same run.
- 2026-12-02: CI `46751060292` failed at patch apply again: `0082` (`arm_init.c`), because the inline marker sat between `mark(1)` and `arm_setup_pre_sign()`, the context of 0082 and 0195. Marker moved to after `mark(3)` (ml_parse_cpu_topology). CI `46752894102` started (push). No kernel artifact yet: the xnu-kernel artifact of a failed run holds only build.log, so check `gh run view --job <id> --log-failed` first.
- 2026-12-02: root 18.7.12 DONE (resume #4, log `research/ios18/root-build-4.log`). Verify passed (0 FAIL), `research/ios18/ios18-root-full.simg` written (16.6 GB sparse, raw consumed). SSH job: dash as `/bin/sh`, dropbear key-only on port 22, `authorized_keys` = `~/.ssh/joyeuse_ed25519.pub`, host keys generated, launchd job `org.bergamota.dropbear`. Skipped (no Mac tools in berga-tools-v3): appreg, posterboard, bluetooth, wallpaper, bglrender, jailbreak.
- 2026-12-02: flashing the root into `userdata` is DESTRUCTIVE (Android data). Ask the user before `fastboot flash userdata`. A RAM boot of the kernel (no flash) first.
- 2026-12-02: the user approved the flash ("прошивай"). `sudo fastboot -S 512M flash userdata research/ios18/ios18-root-full.simg` started (PID 987254). `-S 512M`: stay below the device's 768 MiB max-download-size and avoid the known large-image fastboot hang. If fastboot hangs, the fallback is Enxerto's own fastboot with the delta flasher (`tools/bergamota-flash.py`).
- 2026-12-02: flash attempt 1 failed at sparse chunk 19/32: `FAILED (Error reading sparse file)` (host side, before the data reached the phone). The phone stayed in fastboot. The image is healthy: `dd` read all 16.6 GB at 103 MB/s, `simg2img SIMG /dev/null` exit 0, btrfs stats all zero. Retry 2: `-S 256M` (PID 988938). If it fails the same way, flash the raw image instead (`simg2img` to a 20 GB raw file, then `fastboot flash userdata` with no `-S`).
- 2026-12-02: flash attempt 2 with `-S 256M` hung in the kernel on `usbfs_start_wait_urb` (bulk URB); `/proc/<pid>/stack` showed `do_proc_bulk -> usbdev_do_ioctl`. `fastboot` has no USB timeout, the process sat in state `D` for 13+ min. Recovery that worked: `sudo kill -9` the process, unbind/rebind the port (`2-2`) did NOT reset the bus, so unbind/rebind the EHCI controller: `echo 0000:00:12.2 > /sys/bus/pci/drivers/ehci-pci/unbind`, sleep, then `bind`. The phone re-enumerated (`Bus 002 Device 002`) and `getvar product` answered again. So a hung fastboot on this host is fixed by resetting the EHCI controller, not by replugging alone.
- 2026-12-02: flash attempt 3 (`-S 256M`, progress logged to `research/ios18/flash-3.log`, PID 991740) started after the phone answered `getvar product`.
- 2026-12-02: kernel CI `46752894102` SUCCESS. Artifact `xnu/out-run3/kernel.development.bergamota` (19.4 MB), `errors.txt` empty, patch 0010 carries the green marker (`bergamota_mark` x8). Payload + Enxerto image built: `enxerto/out/enxerto-boot.img` (19.7 MB), cmdline with `bergamotausb=2 rd=ufsroot0 ufsrw=1 rootrw=1`. Next: host listener `tools/bergamota-usbnet.sh`, then `fastboot boot` (warn first).
- 2026-12-02: USB patches for joyeuse (`0072`: `QUSB2_PA` 0x88e3000 for `xiaomi,joyeuse`; `0109`: PWR_CTRL1 fix on by default for joyeuse). Commit pushed, CI push run `46748230565` (queued).
- 2026-12-02: flash attempt 3 SUCCESS: 64/64 sparse chunks (256M), no failures, 437.8 s. `userdata` holds the iOS 18.7.12 root (`research/ios18/ios18-root-full.simg`). No hash verification from ABL fastboot; the boot is the test.
- 2026-12-02: boot test 3 prepared: Enxerto + kernel (`xnu/out-run3`, green marker) + joyeuse ADT, cmdline `bergamotausb=2 rd=ufsroot0 ufsrw=1 rootrw=1`; host listener `tools/bergamota-usbnet.sh logs/usb-run3.txt` (UDP 5140) started before `fastboot boot`.
- 2026-12-02: BOOT TEST 3 RESULT (photo): the kernel runs on joyeuse. Early console prints `BERGAMOTA EARLY 1..20` (arm_init, PE_init_platform, ml_parse_cpu_topology, cpu_bootstrap, kernel_startup_bootstrap, cpu_init, arm_vm_init, kernel_stage*, kprintf, fbcon) and the green marker shows. Then `BERGAMOTA EARLY PANIC: unexpected SIGKILL of launchd (OS_KILLED)`, namespace 9. Per `docs/IOS18_PORT.md` this is the platform check (alien binary): the minimal cmdline lacked `unentitled_ios_sim_launch=1`. The kernel's AMFI stand-in (patches 0025/0136) plus `unentitled_ios_sim_launch=1` + `launchd_unsecure_cache=1` are this tree's way to run the ad-hoc-signed iOS 18 userland; there is no separate `cs_enforcement_disable` in it. No USB device and no livelog at 40 s, so the kernel did not reach USB init before the panic.
- 2026-12-02: `dtbo.img` (backup) parsed: 3 valid DTBs (panel variants). Touch node (fragment@68, target `qupv3_se11_spi`): `compatible = "focaltech,fts", "novatek,NVT-ts-spi"`, `spi-max-frequency = 8 MHz`, `reg = 0`, `interrupts = <13 2>`, `focaltech,reset-gpio = <&tlmm 8 1>`, `focaltech,irq-gpio = <&tlmm 9 2>`, max 10 touches, display coords 1080x2400. SPI pins gpio53-56, function `qup15` (stock DT pinctrl). FT8756 is a TDDI (Huaxing panel driver + touch in one chip). The `0161` FT8719 driver is I2C (bit-banged on sweet/beryllium pins), so it cannot be used as is; the FTS register protocol (0x00 mode, 0x02 count, 6-byte records from 0x03) is shared, the transport is SPI. The miatoll reference loaded touch firmware over SPI (RAM-load); plan: probe first, add the FW load only if the chip is silent.
- 2026-12-02: wallpaper/rdar: `tools/mg-artwork-xr.sh` needs SSH + `plutil`; dropbear closes at kex (`kex_exchange_identification: Connection closed by remote host`, log shows dropbear syscall errors), so the fix is done offline on the root image: `simg2img` to `research/ios18/root-edit.img` (20 GB), mount hfsplus rw, edit `.../systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist` (ArtworkDeviceScaleFactor=2, ArtworkDeviceSubType=1792, ArtworkDeviceProductDescription="iPhone XR"), `img2simg`, reflash userdata.
- 2026-12-02: wallpaper/posterboard tools staged: `berga-tools-v3` ships them as `sweetnet/ios18/sweet*`, Renegade wants `bergamotanet/ios18/bergamota*`. Copied to `research/bergamotanet/ios18` and renamed (uicache, fp.dylib, prefs, metrics, posterset, iconstyle, open, BergamotaRun.app, log, shot, sample, touch). `renegade update` (twice) applied: `bergamotafp.dylib` installed and linked into PosterBoard; firstboot job `org.bergamota.renegade-firstboot` with 40 apps, `wallpaper on` (poster `com.apple.WallpaperKit.CollectionsPoster:5010`, no Metal). Skipped: crimson (no GPU), lsplug (extensions), sbx.
- 2026-12-02: flash attempt 4 (updated root with wallpaper) SUCCESS: 64/64 chunks, 457 s. `fastboot boot` failed once at send (`No such device`), retried OK. System booted; host USB net `enp0s18f2u2` (ping 192.168.7.2 OK), livelog resumed.
- 2026-12-02: touch: the existing Bergamota touch driver probes the sweet I2C path and stops at `BERGAMOTA TOUCH: GCC branch 0x18010 halted (0x8000000a)` (wrong bus for joyeuse). User approved porting the FT8756 SPI driver from `olaffx/ios-miatoll` (`0098-sweet-ft8756-spi.patch`: bit-bang SPI on gpio53-56, FTS protocol, embedded FW). Add attribution in NOTICE.
- 2026-12-02: BOOT TEST 4 SUCCESS so far (`logs/usb-run4.txt`, live over USB): the kernel reaches iOS 18.7.12 userspace on joyeuse. launchd, backboardd (PID 61), appprotectiond, containermanagerd(_system), lsd run; the Sandbox/AMFI stand-ins answer; backboardd opens `BergamotaHIDTouch` and `BergamotaHIDButtons` (both return 0); `SpringBoard` starts (`IOK SpringBoard: path IODeviceTree:/arm-io`, `/product`) and presents frames: `BERGAMOTA FB: stats ... mode=copy hz=59 ... swaps=2 copy_frames=1`. No panic. Livelog: CDC-ECM `1209:0001 "Sweet iOS (USB Ethernet)"`, host `enp0s18f2u2` (MAC 02:00:5e:77:ee:01), UDP 5140. Next: photo of the screen; then touch (FT8756 on SPI) and display polish.
- 2026-12-02: payload run4 built with the full Bergamota launchd args (305 bytes): `debug=0xc serial=3 cpus=8 keepsyms=1 -noprogress rd=ufsroot0 unentitled_ios_sim_launch=1 ignition_level=1 wdt_test=no_user_checkin ufsrw=1 rootrw=1 launchd_unsecure_cache=1 wdt=-1 bergamotafb_noconsole=1 bergamotafb_hz=30 bergamotafb_scale=2 bergamotausb=2 bergamotaarm64e=1 launchd_disable_all_timeouts=1`; `enxerto/out/enxerto-boot.img` (19.7 MB). Ready for boot test 4.
- 2026-12-02: touch port prep: reconstructed the exact final `bsd/dev/bergamota_touch.c` of this tree from the series (0060 base + all later touch patches in order) -> `research/touch/bergamota_touch.c` (1237 lines, ignored by git). The miatoll `0098` code (12.6k lines, ~11k of it the FT8756 FW blob) uses its own helpers (`touch_gpio_mi`, `touch_pad`, `st.sp_*`, WEST tile `0x03500000`), so the port is: add `sp_clk/mosi/miso/cs` + WEST base to our `st`, add the bit-bang SPI + FTS protocol + FW download (from 0098, attribution in NOTICE) and hook it into our probe/poll as a new kind before the I2C probes.
- 2026-12-02: wallpaper status after the flash: firstboot job started and ran `bergamotauicache`; no `bergamotaposterset` line yet, lock screen still black, `rdar:45025538` stays. The rdar needs the MobileGestalt artwork cache (created at boot, not present in the image); the documented fix edits it over SSH, and dropbear dies at `__mac_syscall "AMFI" op=90` / `crossarch_trap(38) e=45`. Next: either make the AMFI stand-in answer op 90 / fix dropbear, or pre-seed the cache in the image.
- 2026-12-02: rdar/wallpaper route (b'): added XR identity `n841ap` to `tools/mkadt.py` (product node from the XR IPSW's DeviceTree.n841ap.im4p -> `research/joyeuse/n841ap.adt`). Built `research/joyeuse/joyeuse-xr-hi-2x.adt` (13220 bytes) and the payload `payload-xr.bin`; Enxerto images kept as `enxerto/out/enxerto-boot-xr.img` and `enxerto-boot-d22.img`. Test: boot the xr image (RAM) and check the lock screen for `rdar:45025538`/wallpaper.
- 2026-12-02: XR identity boot: system boots and starts noticeably faster, SpringBoard renders, but `rdar:45025538` and the black wallpaper stay. Cause: the MobileGestalt cache was built in the earlier D22 boot and persists in `userdata`; an ADT identity change does not rebuild it. Decisive test: reflash the root image (no cache in it) and boot with the XR ADT, so MobileGestalt builds the cache fresh from N841; the firstboot job also runs from scratch (appreg + posterset). Flash 5 started (PID 1121329). Boot image: `enxerto-boot-xr.img`.
- 2026-12-02: `rdar:45025538` GONE after the clean-userdata boot with the XR (`n841ap`) ADT: MobileGestalt rebuilt its cache with XR traits (@2x/1792) and UIKit found the status-bar layout. XR identity also boots noticeably faster. Keep `n841ap` as the default ADT identity.
- 2026-12-02: display scale: the XR UI canvas is 828x1792 (@2x), the panel is 1080x2400. The current fb path is `mode=copy` and presents the canvas 1:1 (UI in the top-left, black elsewhere): `bergamotafb_scale=2` (stretch) is only honoured by the scaled/hw path (patch 0126 MDP QSEED3, beryllium). Next: test `bergamotafb_hw=1` (does the SM7125 MDP scaler probe?) or add a CPU nearest-neighbour stretch to the copy path for joyeuse.
- 2026-12-02: native-resolution attempt A (D22 identity, `--display-scale 3 --points 375x812` = canvas 1125x2436, `bergamotafb_scale=0` crop, no stretch): the kernel and SpringBoard run (447 SpringBoard log lines), but the framebuffer copy never presents the 1125x2436 canvas: the screen stays on Enxerto's Apple logo (FB stats `swaps=3` only). The XR canvas 828x1792 presents fine. Conclusion: native 1080x2400 needs fb-driver work (canvas -> panel crop/present for non-XR canvases), not just ADT/cmdline. Revert to `enxerto-boot-xr.img` for the working state; touch is the next milestone.
- 2026-12-02: the user provided `boot18j-touch-working.img` (19 MB): touch works and the resolution is correct. Analysis: it is a sweet/miatoll-tree iOS 18 build — ADT identity D22AP (`xiaomi,sweet`, `xiaomi,miatoll`, `qcom,sm7125`), `display-scale=3`, canvas 1125x2436, node `sweet-fbcon` 1080x2400 stride 4320; kernel xnu-11215.81.4 (Darwin 24.3.0) with the FT8756 SPI driver symbols (`_fts_maps`, `_fts_fw_huaxing`, `_fts_xfer`, `_fts_dpram_write`) and the Bergamota touch driver strings. Our tree uses `bergamota-fbcon`; the Bergamota fb does not present the 1125x2436 canvas, the sweet-fb does — that is why this image shows the UI correctly. Cmdline: `rd=ufsroot0 ... bergamotaarm64e=1 unentitled_ios_sim_launch=1 launchd_unsecure_cache=1 ufsrw=1 rootrw=1` (no bergamotausb). Extracted payload/kernel/ADT to `research/joyeuse/working-touch/` (ignored). Integration = port sweet-fb canvas presentation + the 0098 FT8756 driver into our tree, or obtain the source tree that built this image.
- 2026-12-02: source hunt: `samrat1games/ios-miatoll` is an iOS 16 tree (xnu-8796) but holds the exact reference patches for the pieces the working image uses: `0082-miatoll-ft8756-spi-touch`, `0083-miatoll-ft8756-fw-download`, and the `sweet-fb` series (`0003`, `0046`, `0056`, `0084`, `0085`). Copies in `research/touch/samrat/` (ignored). The working image's own tree (Bergamota TOUCH + FT8756 + sweet-fb on xnu-11215) is not public in the user's list. Plan: port FT8756 into our `bergamota_touch.c` (patch `0220`), then port sweet-fb canvas presentation (or the sweet-fb driver) for the 1125x2436 canvas -> 1080x2400 panel. The working image stays the usable system meanwhile.
- 2026-12-02: touch patch `0220-joyeuse-ft8756-touch.patch` (11886 lines) built: new `bsd/dev/bergamota_touch_fts.c` (self-contained FT8756 bit-bang SPI qup15 gpio53-56 WEST, FTS protocol, embedded huaxing FW, per-finger HID via `bergamota_hid_touch`) plus 4 hooks in `bergamota_touch.c` (kind `TOUCH_FT8756SPI`, probe gated on `xiaomi,joyeuse`, name in the selected line, poll branch) and the `bsd/conf/files` entry. Patch applies cleanly to the reconstructed tree; `conf/files` hunk validated standalone. Pushed for CI.
- 2026-12-02: FT8756 TOUCH WORKS on our own kernel (`enxerto/out/enxerto-boot-touch.img`, kernel from CI run 46840539139 + XR ADT, `bergamotausb=2`, XR canvas 828x1792). The live log only caught maps 0-5 failing (the 64K ring rotated before the host stream), but the user confirms full touch. So the self-contained port (patch 0220: bit-bang SPI qup15 gpio53-56, FTS protocol, embedded huaxing FW, HID) is functional on joyeuse. This is the fast Bergamota kernel + working touch ("best of both worlds"); the display stays the XR canvas (UI smaller than the 1080x2400 panel).
- 2026-12-02: next display test idea (no stretch): ADT identity D22AP, `--display-scale 3 --points 360x800` -> canvas 1080x2400 == panel (1:1 copy, no crop/scale), `bergamotafb_scale=0`. Risk: 360x800@3x is not a real iPhone; the rdar may return. Alternative: keep XR canvas (works, fast) and fix the Bergamota fb copy for the 1125x2436 canvas (the D22 @3x attempt did not present: swaps=3, screen stayed on Enxerto's Apple logo).

## Milestone Update (2026-12-05 — Joyeuse SM7125 Full Bring-Up Integration)

### Completed (Verified Locally)
- **Enxerto (`BOARD=joyeuse`)**: SM7125 QUSB2 PHY `0x88e3000`, PM6150/PM6150L SPMI, built-in `oem sweetlog` + `get_staged` log extraction; 0 ABS64 relocs; `fastboot_test` 519/519 checks, 0 failures.
- **Heartwood XNU (`xnu/patches-11215/1200..1222`)**: 9 new patches on top of unmodified upstream `0003..1157`:
  - `1200`: board helpers, arm64 DYLD/AMFI policy, IMEM/WDT/poweroff, USB net & SMMU
  - `1201`: 2x fullscreen display/touch scaling, PM6150/PM6150L SPMI, WLED5 backlight
  - `1202`: keys, PM6150 RTC, QG OCV battery model, SMB5 charger watchdog pet
  - `1203`: SM7125 OSM cpufreq (6x A55 + 2x A76) and PMIC5 RPMh allow-lists
  - `1204`: AW8624 haptics on shared I2C4 (TLMM WEST GPIO 115/116) + PM6150L torch probe
  - `1210`: Adreno 618 (`0x06010800`), GMU (`a618_gmu.bin`), GBIF, LLCC, cmd-db locator, `a615_zap`, IOKit `BergamotaGPUChipID`
  - `1220`: WCN3990 BT UART SE3 (`0x88c000`), TLMM SOUTH GPIOs 38..41, GCC vote `0x52008`, PMIC5 rails
  - `1221`: WCN3990 Wi-Fi (SMMU `0xc0`/`0xc1`, `wlan_fw_region@93900000`, PMIC5 rails), MPSS TrustZone PAS(4) (`modem_region@86000000`), `bergamota_80211` gate
  - `1222`: TI TAS2562 SmartPA (`0x4c` on shared I2C4, reset GPIO 51, IRQ GPIO 33, `/dev/bergamota-audio`, `kern.bergamota_audio`)
  - All 19 touched XNU source files compile-checked cleanly via `tools/xnu-cc.py` (0/19 failures) and verified via clean `git am --3way` onto `joyeuse-base`.
- **Userspace Graphics (Linux/WSL2 arm64e cross-build)**:
  - `gpu/freedreno-bergamota/` + `gpu/eagl/`: dynamic `BergamotaGPUChipID` `libdrm.2.dylib`, Mesa 25.0.7 Freedreno `libOSMesa.8.dylib`, `OpenGLES.framework/OpenGLES`, `bgl-launch` — all `ARM64 E USR00`, PAC-stripped, signed, 4/4 `fixupcheck.py` passing.
  - `gpu/metal/` (MIT Chlorophyll): host `air2nir` + `ir3_compiler` verified on iOS 18.7.12 QuartzCore `default.metallib` (`--chip 0x06010800`: 178 read, 168/178 translated & ir3-compiled, 119/119 fragment, 41/41 vertex); iOS `libbgair.dylib`, `Chlorophyll.bundle`, `bgmtl-inject.dylib` all `ARM64 E USR00`, PAC-stripped, signed, 6/6 `fixupcheck.py` passing.
  - `tools/build-crimson-turnip.sh`: optional out-of-tree builder for Crimson + Mesa 26.2.5 Turnip into gitignored `research/crimson-build/`.
- **Repo Integrity**: `tools/validate-repo.py` passes (301 patches, 49 Python tools, 20 shell scripts); zero proprietary blobs, SSH keys, or GPL/LGPL files tracked.

### Untested on Device (Pending Manual Fastboot Flashing)
- All kernel/userspace bring-up paths are compile- and host-verified only; on-device hardware behavior must be verified manually via `fastboot boot` starting with `enxerto-boot-joyeuse-safe.img`.

## Milestone Update (2026-12-13 — Enxerto Bring-Up Fixes & Live SWEETLOG Capture)

### Kernel Series (`xnu/patches-11215/1223..1226`)
- Commits `de4e2c8` (`1223`), `1268c28` (`1224`), `37bf557` (`1225`), `35a4f33` (`1226`): SM7125 DPU 6.2/QSEED3 FB, Adreno 618 QFPROM speed-bin & DCVS/recovery, PM6150 PON pull-ups & SPMI `DROPPED` retry, DWC3 EP0 ZLP/`SETSTALL`/QUSB2 `0x01`, WCN3990/WCN3991 BT (`GENI v2.7` 1x8 RX, HWCG `s_ahb`) + Wi-Fi/MPSS/UFS fixes.
- Heartwood CI run `47600988182` on `35a4f33` succeeded (`xnu-kernel` verified).

### Enxerto & Tooling Fixes (Host-Verified; `enxerto/out/bergamota-fastboot.img` Rebuilt)
- `enxerto/charge_mode.{h,c}`: `charge_wanted()` prioritizes `bergamota.charge=` > `bergamota.fastboot=1` > non-destructive `IMEM_RESTART_REASON == RR_BERGAMOTA` (`0x42455247U`) so ABL's `androidboot.mode=charger` no longer hijacks `bergamota-fastboot.img` or `bergamotareboot bergamota`; `charge_run()` enables PM6150 PON pull-ups (`0x0870`) and suppresses boot-held/latched `RESIN_N`/`KPDPWR_N` until clean release (`charge_keys_step()`).
- `enxerto/pmic.{h,c}`: fixed `read_allowed()` on `BOARD_JOYEUSE` (`SID_PM8998 == SID_PMI8998 == 0` previously shadowed `0x08`), allowing `0x08, 0x10..0x13, 0x16, 0x48, 0xb6` on sid `0` and `0xd8, 0xd9` on `SID_WLED` (`5`); added `SP_STATUS_DROPPED` retry, QG `0x8000` invalid voltage/current rejection + `QG_SUBTYPE` check, `0x0870` pull-ups, and `PON_SOFT_RB_SPARE` (`0x088f[7:1]`) reboot mode (`pmic_pon_reboot_mode()`).
- `enxerto/usb_dwc3.{h,c}`, `enxerto/usb_power.c`: `QUSB2_PLL_LOCKED` = `0x01u` (`BOARD_JOYEUSE`), guarded SDM845 vs SM7125/SM7150 `usb_cbcr[]`, added `CBCR_IS_HWCG` handling, aborted `usb_dwc3_init()` cleanly with `USB_E_SMMU` on `smmu_rc < 0`, and ported XNU `1224` DWC3 EP0 fixes (`ud_stall()` in `ud_bus_reset()`, `UD_TRB_IN 0x1080` + ZLP, `setup_pending`, `XferNotReady(data)` recovery).
- `enxerto/bergamota.c`: `hw_reset()` on `BOARD_JOYEUSE` now writes `PON_SOFT_RB_SPARE` (`0x088f[7:1]`) + `IMEM_RESTART_REASON`, then `PSHOLD = 0` + 2 s `PSCI_SYSTEM_RESET` fallback (matching XNU `0137`/`1200`) so `fastboot reboot-bootloader` lands in ABL instead of booting `boot`.
- `enxerto/build.sh` & `enxerto/host_test.c`: added unit tests covering `charge_wanted()`, `charge_keys_step()`, and mock SPMI `pmic.c` paths (`host_test: 71 checks, 0 failures`; `fastboot_test: 519 checks, 0 failures`; `0` `ABS64` relocs).
- `tools/bergamotanet/bergamotagrowroot.c`: queries `/dev/ufsroot0` (`/dev/rufsroot0` fallback) via `DKIOCGETBLOCKSIZE`/`DKIOCGETBLOCKCOUNT` with fallback to `54791 MiB` (`RESERVE_MIB` `64 MiB` kept for `SWEETLOG`/self-test).
- `tools/bergamota-log-pull.sh`: verifies `version-bootloader` contains `bergamota` before running `oem sweetlog`.

### Live On-Device Observations (`logs/sweetlog.bin` / `logs/sweetlog.txt`)
- Prior to the `0x088f` `reboot-bootloader` fix, RAM-booted `enxerto/out/bergamota-fastboot.img` enumerated `bergamota0001` (`18d1:4ee0`, `version-bootloader: bergamota-2`, `usb-speed: high`) in 7 s and extracted `logs/sweetlog.bin` (`4,198,400` B -> `logs/sweetlog.txt` `4,194,304` B, wrapped tail `up_s=1766..6152`, flush `#730`).
- **Healthy in `SWEETLOG`**: WLAN + MPSS (`echo 100/100 ok`, `rmtfs 3 reads / 4 writes`), UFS (`err 0` across 30k reads / 46k writes), PM6150 SMB5 charger (`wdog_ok=1`), OSM cpufreq scaling, PON keys (`key=0 down=1`), Adreno 618 (`on level 1`, 0 hangs/recoveries).
- **Failing on `iOSRoot` (userspace)**: `BERGAMOTA HFSINC` (`hfs_cnode.c:946`) fired 8,191x (`hfs_mark_inconsistent` returning `EINVAL`), `SpringBoard` crashed 4x with `NSCocoaErrorDomain Code=640 ... is out of space` on `/var/mobile/Library/Caches/MappedImageCache/Session` (stalling FB at `swaps=3`), and `appprotectiond` (12x `sig 11`) + `xpcproxy` (8,201x) churned on the full/corrupted 20 GiB unjournaled HFS+ image (`BERGAMOTA_QUIET=1` was also absent from that root build).

### Next
1. Verify `fastboot -s bergamota0001 reboot-bootloader` returns directly to ABL fastboot (`18d1:d00d`) with the rebuilt `enxerto/out/bergamota-fastboot.img` (warn user before fastboot commands).
2. Rebuild/flash a clean larger `iOSRoot` image with `BERGAMOTA_QUIET=1` (ask user before any destructive `userdata` flash), or grow a clean uncorrupted root with `bergamotagrowroot`.
