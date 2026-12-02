#!/usr/bin/env python3
"""Run a 4-core CPU load and log the board's power rails to disk once per second.

If the machine resets, the last lines of the log show what the rails did just before.
Each line is fsynced, so it survives a hard reset.

  python3 -I kernel/load-log.py [--no-load] [seconds] [logfile]      (no root needed)

Default: 600 s of load, log in kernel/build/load-log.csv. With --no-load it only logs,
so it can run next to a real workload such as build.sh (give it a long time, then Ctrl-C). Samples: summed SoC-rail W,
the 5 V input, 3V3_SYS, core voltage and current, SoC temperature, CPU frequency,
throttle flags, and the battery gauge (voltage, current, status, mains online).
"""
import os, re, subprocess, sys, time

VCG = "/usr/local/bin/vcgencmd"
HERE = os.path.dirname(os.path.abspath(sys.argv[0]))
args = [a for a in sys.argv[1:] if a != "--no-load"]
no_load = "--no-load" in sys.argv[1:]
secs = int(args[0]) if len(args) > 0 else 600
log = args[1] if len(args) > 1 else os.path.join(HERE, "build", "load-log.csv")

def rd(p):
    try:
        with open(p) as f:
            return f.read().strip()
    except OSError:
        return ""

def vc(*a):
    return subprocess.run([VCG, *a], capture_output=True, text=True).stdout

def rails():
    I, V = {}, {}
    for l in vc("pmic_read_adc").splitlines():
        m = re.match(r"\s*(\w+?)_A current\(\d+\)=([\d.]+)A", l)
        if m: I[m[1]] = float(m[2])
        m = re.match(r"\s*(\w+?)_V volt\(\d+\)=([\d.]+)V", l)
        if m: V[m[1]] = float(m[2])
    w = sum(I[r] * V[r] for r in I if r in V and r not in ("HDMI", "3V3_DAC", "3V3_ADC"))
    return w, V, I

os.makedirs(os.path.dirname(log), exist_ok=True)
bat = "/sys/class/power_supply/battery"
mains = "/sys/class/power_supply/max17048-mains"
procs = []
with open(log, "w") as f:
    def put(s):
        f.write(s + "\n"); f.flush(); os.fsync(f.fileno())
    put("t_s,total_W,ext5v_V,3v3sys_V,core_V,core_A,temp_C,cpu_khz,throttled,bat_uV,bat_uA,bat_status,mains,governor")
    t0 = time.time()
    for _ in range(0 if no_load else 4):
        procs.append(subprocess.Popen("while :; do head -c 268435456 /dev/zero | sha256sum >/dev/null; done",
                                      shell=True))
    try:
        while time.time() - t0 < secs:
            w, V, I = rails()
            temp = vc("measure_temp").strip().replace("temp=", "").replace("'C", "")
            thr = vc("get_throttled").strip().replace("throttled=", "")
            put(",".join(str(x) for x in [
                round(time.time() - t0, 1), round(w, 3), V.get("EXT5V"), V.get("3V3_SYS"),
                V.get("VDD_CORE"), I.get("VDD_CORE"), temp,
                rd("/sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq"), thr,
                rd(bat + "/voltage_now"), rd(bat + "/current_now"), rd(bat + "/status"),
                rd(mains + "/online"), rd("/sys/devices/system/cpu/cpufreq/policy0/scaling_governor")]))
            time.sleep(0.5)
    finally:
        for p in procs:
            p.terminate()
        if not no_load:
            subprocess.run(["pkill", "-f", "sha256sum"], capture_output=True)
print("finished without a reset; log:", log)
