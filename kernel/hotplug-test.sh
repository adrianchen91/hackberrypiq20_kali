#!/bin/bash
################################################################################
# Script: kernel/hotplug-test.sh
# Description: Take CPU1 offline and bring it back, report whether the re-online works.
#              Used to test the PSCI CPU_OFF -> CPU_ON failure on the CM5 with different
#              kernel command lines (kvm-arm.mode=none, id_aa64mmfr1.vh=0).
# Usage: sudo bash kernel/hotplug-test.sh [CPU]      (default 1)
# A failed re-online leaves that CPU offline until the next reboot.
################################################################################
set -u
CPU="${1:-1}"
[[ $EUID -eq 0 ]] || { echo "run as root: sudo bash $0" >&2; exit 1; }
P=/sys/devices/system/cpu/cpu$CPU/online
[[ -e $P ]] || { echo "cpu$CPU has no online control" >&2; exit 1; }
echo "cmdline: $(cat /proc/cmdline | tr ' ' '\n' | grep -E 'kvm-arm|id_aa64|maxcpus' | tr '\n' ' ')"
echo "kernel exception level: $(dmesg | grep -m1 -o -E 'kvm \[[0-9]+\]: [^,]*|KVM[^.]*' || echo 'no kvm line')"
echo "online before: $(cat /sys/devices/system/cpu/online)"
echo 0 > "$P" && echo "cpu$CPU offline ok"
sleep 1
if echo 1 > "$P" 2>/dev/null && [[ "$(cat "$P")" == 1 ]]; then
    echo "RESULT: cpu$CPU came back online: re-online WORKS with this command line"
    rc=0
else
    echo "RESULT: cpu$CPU failed to come online"
    rc=1
fi
echo "online after: $(cat /sys/devices/system/cpu/online)"
dmesg | tail -8 | grep -E "CPU$CPU|psci|online" || true
exit $rc
