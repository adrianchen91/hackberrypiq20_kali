#!/bin/bash
################################################################################
# Script: kernel/real-suspend.sh
# Description: One real suspend-to-RAM attempt with the hardware watchdog stopped,
#              so a watchdog reset cannot be mistaken for the firmware's behaviour.
#              Boot with maxcpus=1 first (CPU hotplug onlining fails on this board).
#              Runs the staged pm_test levels, then suspends with an RTC wake.
# Usage: sudo bash kernel/real-suspend.sh [SECONDS]      (default 30)
# Outcome by uptime afterwards: unchanged = resumed in place; reset = cold boot;
#              dead past ~60 s = power-cycle, then read the pstore console.
# The watchdog change is a runtime drop-in under /run: any reboot undoes it.
################################################################################
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SECS="${1:-30}"
DROP=/run/systemd/system.conf.d/zz-no-watchdog.conf
[[ $EUID -eq 0 ]] || { echo "run as root: sudo bash $0" >&2; exit 1; }

echo "online CPUs: $(cat /sys/devices/system/cpu/online) (expect 0 with maxcpus=1)"
echo "uptime since: $(uptime -s)"
mkdir -p /run/systemd/system.conf.d
printf '[Manager]\nRuntimeWatchdogSec=0\nRebootWatchdogSec=0\n' > "$DROP"
systemctl daemon-reexec; sleep 2
echo "systemd RuntimeWatchdogUSec: $(systemctl show -p RuntimeWatchdogUSec --value) (expect 0)"
WD=/sys/class/watchdog/watchdog0
state() { cat $WD/state 2>/dev/null; }
echo "watchdog0: state=$(state) timeleft=$(cat $WD/timeleft 2>/dev/null)"
# Prove the hardware timer is stopped: a running 15 s timer resets the board mid-suspend and
# looks like the firmware doing it. "inactive" means nothing is pinging or arming it.
sleep 20
if [[ "$(state)" == active ]]; then
    echo "ABORT: the hardware watchdog is still armed 20 s after stopping systemd's use of it" >&2
    echo "       (timeleft=$(cat $WD/timeleft 2>/dev/null)); a suspend now would be reset by it." >&2
    rm -f "$DROP"; systemctl daemon-reexec; exit 3
fi
echo "watchdog0 after 20 s: state=$(state): not armed"
echo "starting; the screen will go off. No sign of life after about 60 s: power-cycle."
date +"alarm set for ${SECS}s; suspend starts about now: %T" | tee -a "$HERE/build/real-suspend.times"
"$HERE/test-suspend.sh" --debug --real "$SECS"
rc=$?
rm -f "$DROP"; systemctl daemon-reexec; sleep 2
echo "back: uptime since $(uptime -s); watchdog restored: $(systemctl show -p RuntimeWatchdogUSec --value)"
exit $rc
