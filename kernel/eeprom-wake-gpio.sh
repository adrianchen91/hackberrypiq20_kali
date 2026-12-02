#!/bin/bash
################################################################################
# Script: kernel/eeprom-wake-gpio.sh
# Description: Set WAKE_ON_GPIO=1 in the Pi bootloader EEPROM config, keeping every other
#              setting and the SAME bootloader build that is running (2026-11-16, fed420a1).
#              Stages the update on the boot partition; the ROM flashes it at the next reboot.
# Usage: sudo bash kernel/eeprom-wake-gpio.sh            apply (then reboot)
#        sudo bash kernel/eeprom-wake-gpio.sh --revert   set WAKE_ON_GPIO=0 again
#        sudo bash kernel/eeprom-wake-gpio.sh --dry-run  show the new config, change nothing
# A backup of the config before the change is kept in kernel/build/eeprom-config.before.
################################################################################
set -eu
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMG=/opt/rpi-eeprom/firmware-2712/latest/pieeprom-2026-11-16.bin
VCG=/usr/local/bin/vcgencmd
VAL=1; DRY=0
case "${1:-}" in --revert) VAL=0;; --dry-run) DRY=1;; "") ;; *) echo "unknown option $1" >&2; exit 1;; esac
[[ $EUID -eq 0 ]] || { echo "run as root: sudo bash $0" >&2; exit 1; }
[[ -f $IMG ]] || { echo "missing $IMG" >&2; exit 1; }

# The image must be the build that is running, otherwise this would change the bootloader.
RUN_TS="$($VCG bootloader_version | awk '/^timestamp/{print $2}')"
IMG_TS="$(strings "$IMG" | grep -m1 -E '^BUILD_TIMESTAMP=' | cut -d= -f2 || true)"
echo "running bootloader timestamp: $RUN_TS; image timestamp: ${IMG_TS:-unknown}"
if [[ -n $IMG_TS && $IMG_TS != "$RUN_TS" ]]; then
    echo "ABORT: the image is not the running bootloader build" >&2; exit 2
fi

mkdir -p "$HERE/build"
CUR="$HERE/build/eeprom-config.before"
NEW="$HERE/build/eeprom-config.new"
[[ -f $CUR ]] || $VCG bootloader_config > "$CUR"
$VCG bootloader_config > "$NEW"
if grep -q '^WAKE_ON_GPIO=' "$NEW"; then
    sed -i "s/^WAKE_ON_GPIO=.*/WAKE_ON_GPIO=$VAL/" "$NEW"
else
    echo "WAKE_ON_GPIO=$VAL" >> "$NEW"
fi
echo "--- diff (current -> new) ---"; diff <($VCG bootloader_config) "$NEW" || true
[[ $DRY -eq 1 ]] && { echo "dry run: nothing staged"; exit 0; }

OUT="$HERE/build/pieeprom-wake.bin"
rpi-eeprom-config --config "$NEW" --out "$OUT" "$IMG"
rpi-eeprom-update -d -f "$OUT"
echo
echo "Staged. Reboot to flash it (do not power off during the update, about 10 s)."
echo "After the reboot: $VCG bootloader_config | grep WAKE_ON_GPIO"
