#!/bin/bash
# Install the five-level fan curve for the Pi 5 / CM5 PWM fan.
#
#   sudo bash fan/install.sh            apply (takes effect at the next boot)
#   bash fan/install.sh --dry-run       render and compile, show the config.txt change
#   sudo bash fan/install.sh --restore  put back the config.txt saved on first install
#
# Levels 1-4 use the stock fan_tempN dtparams. Level 5 is a new trip added by the
# hackberry-fan5 overlay, because the stock device tree only has four. PWM is 0-255.
# Edit the numbers below, then run this again.
T=(45000 50000 58000 65000 72000)   # millicelsius at which each level starts
H=(3000  4000  4000  5000  5000)    # hysteresis: stays on until this far below
S=(130   160   190   225   255)     # PWM speed for each level

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CFG=/boot/firmware/config.txt
OVL=/boot/firmware/overlays/hackberry-fan5.dtbo
mode=apply
case "${1:-}" in --dry-run) mode=dry ;; --restore) mode=restore ;; "") ;; *) echo "usage: $0 [--dry-run|--restore]" >&2; exit 2 ;; esac

if [[ $mode == restore ]]; then
    [[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
    [[ -f $CFG.pre-fan ]] || { echo "no $CFG.pre-fan to restore" >&2; exit 1; }
    cp "$CFG.pre-fan" "$CFG"; rm -f "$OVL"; echo "restored $CFG and removed the overlay"; exit 0
fi

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
sed -e "s/@S1@/${S[0]}/;s/@S2@/${S[1]}/;s/@S3@/${S[2]}/;s/@S4@/${S[3]}/;s/@S5@/${S[4]}/" \
    -e "s/@T5@/${T[4]}/;s/@H5@/${H[4]}/" "$HERE/hackberry-fan5.dts" >"$tmp/hackberry-fan5.dts"
dtc -@ -I dts -O dtb -o "$tmp/hackberry-fan5.dtbo" "$tmp/hackberry-fan5.dts" 2>"$tmp/dtc.log" \
    || { cat "$tmp/dtc.log" >&2; exit 1; }

cp "$CFG" "$tmp/config.txt"
for i in 0 1 2 3; do
    line="dtparam=fan_temp$i=${T[$i]},fan_temp${i}_hyst=${H[$i]},fan_temp${i}_speed=${S[$i]}"
    if grep -q "^dtparam=fan_temp$i=" "$tmp/config.txt"; then
        sed -i "s|^dtparam=fan_temp$i=.*|$line|" "$tmp/config.txt"
    else
        echo "$line" >>"$tmp/config.txt"
    fi
done
grep -q '^dtoverlay=hackberry-fan5' "$tmp/config.txt" \
    || sed -i '/^dtparam=fan_temp3=/a dtoverlay=hackberry-fan5' "$tmp/config.txt"

echo "--- config.txt change"; diff -u "$CFG" "$tmp/config.txt" || true
if [[ $mode == dry ]]; then echo "(dry run: nothing written)"; exit 0; fi

[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
cp -n "$CFG" "$CFG.pre-fan"
install -m 644 "$tmp/hackberry-fan5.dtbo" "$OVL"
cp "$tmp/config.txt" "$CFG"
echo "installed $OVL; backup $CFG.pre-fan; reboot to apply"
