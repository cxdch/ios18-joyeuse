#!/bin/sh
# Read the BERGAMOTA console log (kernel patch 0047) from the phone:
#   - In Enxerto fastboot (preferred, no recovery needed): `fastboot oem sweetlog` + `get_staged`
#   - Or in recovery (OrangeFox/TWRP): `adb shell dd` of the last 1025 4 KiB blocks of userdata
#   tools/bergamota-log-pull.sh [-s SERIAL] [-f|-a] OUT.txt
set -eu

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
	echo "Usage: $(basename "$0") [-s SERIAL] [-f|-a] OUT.txt"
	echo "Pull the 4 MiB kernel log ring from userdata via Enxerto fastboot (-f) or recovery ADB (-a)."
	exit 0
fi

SERIAL=""
MODE=""
while [ $# -gt 1 ]; do
	case "$1" in
	-s) shift; SERIAL=${1:?Error: -s requires a device serial}; shift ;;
	-f) MODE=fastboot; shift ;;
	-a) MODE=adb; shift ;;
	*) break ;;
	esac
done

out=${1:?usage: bergamota-log-pull.sh [-s SERIAL] [-f|-a] OUT.txt}
mkdir -p "$(dirname "$out")"

FB="fastboot"
ADB="adb"
if [ -n "$SERIAL" ]; then
	FB="fastboot -s $SERIAL"
	ADB="adb -s $SERIAL"
fi

if [ -z "$MODE" ]; then
	if command -v fastboot >/dev/null 2>&1 && [ -n "$($FB devices 2>/dev/null)" ]; then
		MODE=fastboot
	elif command -v adb >/dev/null 2>&1 && [ -n "$($ADB devices 2>/dev/null | awk 'NR>1 && $2!=""')" ]; then
		MODE=adb
	else
		echo "Error: neither fastboot nor adb device found" >&2
		exit 1
	fi
fi

if [ "$MODE" = "fastboot" ]; then
	bl_ver=$($FB getvar version-bootloader 2>&1 || true)
	if ! printf '%s\n' "$bl_ver" | grep -qi 'bergamota'; then
		echo "Error: fastboot device is not Enxerto (version-bootloader: ${bl_ver:-unknown})." >&2
		echo "Hint: RAM-boot enxerto/out/bergamota-fastboot.img first, then re-run with -s bergamota0001." >&2
		exit 1
	fi
	$FB oem sweetlog
	$FB get_staged "$out.bin"
	echo "Pulled 1025 blocks via Enxerto fastboot ($(wc -c < "$out.bin" | tr -d ' ') bytes)" >&2
else
	dev=$($ADB shell 'for d in /dev/block/by-name/userdata /dev/block/bootdevice/by-name/userdata; do [ -e $d ] && readlink -f $d && break; done' 2>/dev/null | tr -d '\r')
	[ -n "$dev" ] || { echo "userdata block device not found on connected device" >&2; exit 1; }
	bytes=$($ADB shell blockdev --getsize64 "$dev" | tr -d '\r')
	skip=$((bytes / 4096 - 1025))
	$ADB exec-out "dd if=$dev bs=4096 skip=$skip count=1025 2>/dev/null" > "$out.bin"
	echo "$dev: $bytes bytes, read blocks $skip.. ($(wc -c < "$out.bin" | tr -d " ") bytes)" >&2
fi

python3 "$(dirname "$0")/bergamota-log.py" "$out.bin" "$out"
