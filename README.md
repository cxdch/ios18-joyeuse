# ios18-joyeuse

Port of iOS 18.7.12 (`22H390`, iPhone XR / `iPhone11,8` / `n841ap` userland) to the Xiaomi Redmi Note 9 Pro
(`joyeuse`, `miatoll` family, Qualcomm SM7125 / Snapdragon 720G, Adreno 618 GPU, Huaxing 1080x2400 panel,
FocalTech FT8756 touch, WCN3990 Wi-Fi/BT, AW8624 haptics, TI TAS2562 SmartPA).

> **Experimental bring-up.** Installing the root image into `userdata` erases Android user data.
> Do not store personal or sensitive data on a device running this port.

## Components

- **Enxerto (`enxerto/`)**: Bootloader built with `BOARD=joyeuse ./enxerto/build.sh` (SM7125 QUSB2 PHY `0x88e3000`,
  PM6150/PM6150L SPMI, built-in fastboot `oem sweetlog` + `get_staged` log extraction without `recovery.img`).
- **Heartwood XNU (`xnu/patches-11215/1200..1222`)**: APSL-2.0 patches layered cleanly on top of upstream
  `0003..1157` (unmodified) adding SM7125/joyeuse support:
  - `1200`: board helpers (`bergamota_board_joyeuse`), arm64 DYLD/AMFI policy, IMEM/WDT/poweroff, USB CDC-ECM net & SMMU
  - `1201`: 2x fullscreen display/touch scaling, PM6150/PM6150L SPMI, WLED5 backlight
  - `1202`: hardware keys, PM6150 RTC, QG OCV battery model, SMB5 charger watchdog pet
  - `1203`: SM7125 OSM cpufreq (6x A55 + 2x A76) and PMIC5 RPMh rail/ARC/DDR allow-lists
  - `1204`: AW8624 haptics over shared bit-banged I2C4 (TLMM WEST GPIO 115/116) + read-only PM6150L torch probe
  - `1210`: Adreno 618 (`0x06010800`) GPU, GMU (`a618_gmu.bin`), GBIF, LLCC, cmd-db AOP MSG RAM locator, `a615_zap`, dynamic IOKit `BergamotaGPUChipID`
  - `1220`: WCN3990 Bluetooth UART (QUPv3_0 SE3 `0x88c000`, TLMM SOUTH GPIOs 38..41, GCC vote `0x52008`, PMIC5 RPMh rails)
  - `1221`: WCN3990 Wi-Fi (`apps_smmu` SIDs `0xc0`/`0xc1`, `wlan_fw_region@93900000`, PMIC5 rails) + MPSS TrustZone PAS(4) (`modem_region@86000000`, SMEM `0x80900000`, APCS `0x17c00000`) + `bergamota_80211` gate
  - `1222`: TI TAS2562 SmartPA speaker amp (`0x4c` on shared I2C4, reset GPIO 51, IRQ GPIO 33, `/dev/bergamota-audio`, `kern.bergamota_audio`)
- **Userspace Graphics (`gpu/`)**:
  - `gpu/freedreno-bergamota/` & `gpu/eagl/`: dynamic `BergamotaGPUChipID` Freedreno libdrm (`libdrm.2.dylib`),
    Mesa 25.0.7 Freedreno `libOSMesa.8.dylib`, and `OpenGLES.framework` (`bglrender=1`).
  - `gpu/metal/`: vendored MIT `ry-diffusion/Chlorophyll` retargeted for Adreno 618 (`0x06010800`) providing
    `libbgair.dylib`, `Chlorophyll.bundle`, and `bgmtl-inject.dylib` (`chlorophyll=1`).
  - `tools/build-crimson-turnip.sh`: optional out-of-tree builder for `ry-diffusion/Crimson` (`chlorophyll`) +
    Mesa `26.2.5` Turnip (`a618`) in gitignored `research/crimson-build/`.
- **Linux/WSL2 Cross-Toolchain & Userspace Root Builder (`tools/`)**:
  - `tools/linux-ios-bin/`: Linux arm64e iOS clang/ld/xcrun/codesign/otool wrappers with `patch-arm64e-abi.py` (`0x80000002` `USR00`).
  - `tools/renegade-rs/`: Rust userspace PAC stripper, `fixupcheck`, HFS+ image builder (`mkhfs`) and Android sparse writer (`img2simg`) — works on stock WSL2 kernels without `hfsplus.ko`.

See [INSTALL.md](INSTALL.md) for build and flashing instructions, and [NOTES.md](NOTES.md) for the current engineering log.

## Credits and License

Built on [ry-diffusion/Bergamota](https://github.com/ry-diffusion/Bergamota),
[ry-diffusion/Chlorophyll](https://github.com/ry-diffusion/Chlorophyll), and
[dipa-studio/ios-sweet](https://github.com/dipa-studio/ios-sweet), with inspiration from the broader
iOS-on-Qualcomm community (`UniXNU`, `hackios-xnu-userland`, `OneiOS`). Hardware facts for `miatoll`/`SM7125`
were verified against device dumps, mainline Linux (`sc7180`/`a6xx`), and reference notes from
`olaffx/ios-miatoll` and `qdizax-w/hakios-sm7125` (no code copied from unlicensed repositories).

Licenses: MIT for all repository files outside `xnu/`; APSL-2.0 for `xnu/` kernel patches.
See [LICENSE](LICENSE), [xnu/LICENSE](xnu/LICENSE), and [NOTICE](NOTICE).
