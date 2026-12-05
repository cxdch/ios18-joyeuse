# Installing ios18-joyeuse on Redmi Note 9 Pro (`joyeuse`)

## Prerequisites

- Unlocked Redmi Note 9 Pro (`joyeuse`, SM7125, UFS) with full partition backups kept safely off-device.
- Local iPhone XR iOS 18.7.12 IPSW (`iPhone11,8_18.7.12_22H390_Restore.ipsw`) and stock device firmware blobs
  extracted into `research/joyeuse/fw/` (see `tools/extract-joyeuse-fw.py`).
- Host with `fastboot` (Windows or Linux/WSL2) and GitHub CLI (`gh`) for CI XNU builds.

## Boot Images

Three boot images are generated under the output directory:

1. `enxerto-boot-joyeuse-safe.img` — Safe first-boot image (CPU framebuffer rendering, GPU/wireless/audio off by default, USB CDC-ECM `192.168.7.2` + Dropbear SSH + SWEETLOG ring).
2. `enxerto-boot-joyeuse-gpu.img` — Full GPU bring-up image (Adreno 618 stage 8 + Freedreno OpenGLES `bglrender=1` + Chlorophyll Metal `chlorophyll=1` + OSM cpufreq).
3. `bergamota-fastboot-joyeuse.img` — Standalone Enxerto fastboot utility with `oem sweetlog` + `get_staged` (replaces `recovery.img` for pulling kernel logs).

## Manual Flashing Steps (Windows PowerShell / CMD)

> **Warning:** Flashing `userdata` erases all Android user data. Xiaomi's stock ABL fastboot can freeze on USB
> after ~20 GB sparse flashes — always keep the device charged and flash manually one step at a time.

1. Reboot the phone into fastboot mode (`Power + Volume Down`) and verify connection:
   ```powershell
   fastboot devices
   fastboot getvar product
   ```
   Confirm `product: joyeuse`.

2. Flash the iOS 18.7.12 root sparse image into `userdata`:
   ```powershell
   fastboot flash userdata D:\ios16andlaterformiatolljoyeuse\out\ios18-root-joyeuse.simg
   ```

3. Test-boot the safe image temporarily (does not overwrite Android's `boot` partition):
   ```powershell
   fastboot boot D:\ios16andlaterformiatolljoyeuse\out\enxerto-boot-joyeuse-safe.img
   ```

4. Once safe boot reaches USB CDC-ECM (`192.168.7.2`), connect over SSH using your generated key:
   ```powershell
   ssh -i ~/.ssh/joyeuse_ed25519 root@192.168.7.2
   ```

5. To test Adreno 618 GPU + OpenGLES + Chlorophyll Metal:
   ```powershell
   fastboot boot D:\ios16andlaterformiatolljoyeuse\out\enxerto-boot-joyeuse-gpu.img
   ```

6. Pulling persistent kernel logs (SWEETLOG) without a recovery image:
   ```powershell
   fastboot boot D:\ios16andlaterformiatolljoyeuse\out\bergamota-fastboot-joyeuse.img
   # Wait 2 seconds for Enxerto fastboot to enumerate on USB:
   fastboot oem sweetlog
   fastboot get_staged sweetlog.bin
   python3 tools/bergamota-log.py sweetlog.bin > sweetlog.txt
   ```

## Optional Crimson + Mesa Turnip Build (Out-of-Tree)

To build optional `ry-diffusion/Crimson` (`chlorophyll` branch) and Mesa `26.2.5` Turnip (`a618`) outside git:
```bash
./tools/build-crimson-turnip.sh all
```
Artifacts are written under `research/crimson-build/` (gitignored).
