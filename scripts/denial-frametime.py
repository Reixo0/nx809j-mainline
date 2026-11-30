#!/usr/bin/env python3
"""Frame times of Denial's phone UI at 144 Hz, measured like Android's gfxinfo.

Runs on the PC. Over ssh it drives the same gesture on the phone each time
(touch events written into the real touchscreen, so Denial sees a finger)
and records every Flutter frame through Denial's benchmark socket
(plugins/denial_desktop/lib/src/dev/desktop_benchmark_binding.dart).

  scripts/denial-frametime.py [--host H] [--runs N] [--json FILE] [SCENARIO...]

Scenarios: idle, drawer-open, drawer-scroll, shade, recents (default: all).
Each starts and ends on the home screen. The phone must be unlocked.

The socket exists only when $XDG_RUNTIME_DIR/denial/benchmark.enabled was
there when Denial started; --enable creates it and restarts nx809j-denial
(which also restarts Android).

Reported per scenario, over all runs: frames; fps while something moves
(frames closer than 50 ms apart); skipped frames, vsyncs inside such motion
that got no frame (pacing, whatever the cause); missed frames, whose build
or raster took over one 144 Hz vsync (6.94 ms, the frames that cost a vsync
in Flutter's pipelined build/raster); and p50/p90/p95/p99 of build, raster
and total (vsync to raster end). For
comparison, Android's own numbers measured on EvolutionX on the same phone
(dumpsys gfxinfo, 2026-11-30) are printed below the table.
"""

import argparse
import json
import statistics
import subprocess
import sys

HOST = "alarm@192.168.1.20"
SSH = [
    "ssh",
    "-o", "UserKnownHostsFile=~/.ssh/known_hosts.nx809j-arch",
    "-o", "HostKeyAlias=172.16.42.1",
    "-o", "ConnectTimeout=5",
]
VSYNC_US = 1e6 / 144

# EvolutionX on this phone, dumpsys gfxinfo (total frame time, ms).
ANDROID = {
    "SystemUI": {"p50": 7, "p90": 8, "p95": 12, "p99": 22, "janky": "0.76%"},
    "Lawnchair": {"p50": 7, "p90": 18, "p95": 24, "p99": 44, "janky": "6.36%"},
}

# Runs on the phone as root: drives touches and talks to the socket.
PHONE = r'''
import json, os, socket, struct, sys, time

SOCK = "/run/user/1000/denial/benchmark.sock"
DEV = "/dev/input/event5"            # synaptics_tcm_touch
SCALE = 10                           # touch units per screen pixel
W, H = 1216, 2688
EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
BTN_TOUCH = 330
ABS_X, ABS_Y = 0, 1
SLOT, POS_X, POS_Y, TRACK = 0x2F, 0x35, 0x36, 0x39
fd = os.open(DEV, os.O_WRONLY)
tracking = [100]

def ev(t, c, v):
    now = time.time()
    os.write(fd, struct.pack("llHHi", int(now), int((now % 1) * 1e6), t, c, v))

def syn():
    ev(EV_SYN, 0, 0)

def at(x, y):
    ev(EV_ABS, POS_X, int(x * SCALE)); ev(EV_ABS, POS_Y, int(y * SCALE))
    ev(EV_ABS, ABS_X, int(x * SCALE)); ev(EV_ABS, ABS_Y, int(y * SCALE))

def swipe(x0, y0, x1, y1, ms, hold_ms=0):
    """A finger from (x0,y0) to (x1,y1) in ms, events every 4 ms (the
    panel's 240 Hz), eased like a real fling, held hold_ms before lifting."""
    tracking[0] += 1
    ev(EV_ABS, SLOT, 0); ev(EV_ABS, TRACK, tracking[0]); at(x0, y0)
    ev(EV_KEY, BTN_TOUCH, 1); syn()
    steps = max(2, int(ms / 4))
    start = time.monotonic()
    for i in range(1, steps + 1):
        t = i / steps
        e = 1 - (1 - t) ** 2
        at(x0 + (x1 - x0) * e, y0 + (y1 - y0) * e); syn()
        time.sleep(max(0, start + i * 0.004 - time.monotonic()))
    if hold_ms:
        time.sleep(hold_ms / 1000)
    ev(EV_ABS, TRACK, -1); ev(EV_KEY, BTN_TOUCH, 0); syn()

def tap(x, y):
    swipe(x, y, x, y, 8, hold_ms=50)

def home():
    """Back to home: a tap on an empty part of it (Denial's recents goes home
    on it, home ignores it). The bottom-edge swipe opens recents from home."""
    tap(W / 2, 1800)
    time.sleep(1.2)

def close_drawer():
    swipe(W / 2, 500, W / 2, 2200, 200)
    time.sleep(1.0)

def call(method):
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(10)
    s.connect(SOCK)
    s.sendall((json.dumps({"method": method}) + "\n").encode())
    data = b""
    while True:
        part = s.recv(1 << 20)
        if not part:
            break
        data += part
    reply = json.loads(data)
    if not reply.get("ok"):
        raise SystemExit(f"{method}: {reply.get('error')}")
    return reply["result"]

def scenario(name):
    if name == "idle":
        time.sleep(2)
    elif name == "drawer-open":
        swipe(W / 2, 2300, W / 2, 700, 250); time.sleep(1.2)
        close_drawer()
    elif name == "drawer-scroll":
        swipe(W / 2, 2300, W / 2, 700, 250); time.sleep(1.0)
        for _ in range(3):
            swipe(W / 2, 2100, W / 2, 900, 150); time.sleep(0.9)
        for _ in range(3):
            swipe(W / 2, 900, W / 2, 2100, 150); time.sleep(0.9)
        close_drawer()
    elif name == "shade":
        swipe(W / 2, 8, W / 2, 1400, 400); time.sleep(0.8)
        swipe(W / 2, 1400, W / 2, 2400, 300); time.sleep(0.8)
        swipe(W / 2, 2400, W / 2, 300, 200); time.sleep(1.0)
    elif name == "recents":
        swipe(W / 2, H - 6, W / 2, 1900, 500, hold_ms=300); time.sleep(1.2)
        home()
    else:
        raise SystemExit(f"unknown scenario {name}")

out = {}
for name in sys.argv[2:]:
    runs = []
    for _ in range(int(sys.argv[1])):
        home()
        call("frames.begin")
        t0 = time.monotonic()
        scenario(name)
        took = time.monotonic() - t0
        result = call("frames.end")
        result["took_s"] = took
        runs.append(result)
    out[name] = runs
print(json.dumps(out))
'''


def ssh(host, command, stdin=None):
    return subprocess.run(
        SSH + [host, command], input=stdin, capture_output=True, text=True
    )


def pct(values, p):
    if not values:
        return float("nan")
    values = sorted(values)
    k = (len(values) - 1) * p / 100
    lo = int(k)
    hi = min(lo + 1, len(values) - 1)
    return values[lo] + (values[hi] - values[lo]) * (k - lo)


def summarize(runs):
    frames = [f for r in runs for f in r["frames"]]
    build = [f[1] / 1000 for f in frames]
    raster = [f[2] / 1000 for f in frames]
    total = [f[3] / 1000 for f in frames]
    missed = sum(1 for f in frames if max(f[1], f[2]) > VSYNC_US)
    # Pacing while something moves: gaps between consecutive frames' vsyncs
    # under 50 ms belong to one animation; each vsync inside such a gap with
    # no frame of its own is a skipped frame, whatever the frame cost.
    active_us = 0.0
    skipped = 0
    for r in runs:
        vs = [f[0] for f in r["frames"]]
        for a, b in zip(vs, vs[1:]):
            gap = b - a
            if gap < 50_000:
                active_us += gap
                skipped += max(0, round(gap / VSYNC_US) - 1)
    moving = sum(1 for r in runs for a, b in zip(r["frames"], r["frames"][1:])
                 if b[0] - a[0] < 50_000)
    return {
        "frames": len(frames),
        "fps": moving / (active_us / 1e6) if active_us else 0,
        "skipped": skipped,
        "skipped_pct": 100 * skipped / (moving + skipped) if moving else 0,
        "missed": missed,
        "missed_pct": 100 * missed / len(frames) if frames else 0,
        "overflow": any(r["overflow"] for r in runs),
        **{
            f"{name}_p{p}": pct(values, p)
            for name, values in (("build", build), ("raster", raster), ("total", total))
            for p in (50, 90, 95, 99)
        },
        "total_max": max(total) if total else float("nan"),
        "mean_total": statistics.fmean(total) if total else float("nan"),
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("scenarios", nargs="*",
                    default=["idle", "drawer-open", "drawer-scroll", "shade", "recents"])
    ap.add_argument("--host", default=HOST)
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--json", help="also save the raw frames here")
    ap.add_argument("--enable", action="store_true",
                    help="create the benchmark marker and restart nx809j-denial")
    args = ap.parse_args()

    if args.enable:
        r = ssh(args.host, "touch /run/user/1000/denial/benchmark.enabled && "
                "sudo systemctl restart nx809j-denial && sleep 10 && "
                "systemctl --user restart calls-ringer; "
                "test -S /run/user/1000/denial/benchmark.sock && echo ready")
        print(r.stdout.strip() or r.stderr.strip())
        if "ready" not in r.stdout:
            sys.exit(1)

    r = ssh(args.host, f"sudo python3 - {args.runs} {' '.join(args.scenarios)}", PHONE)
    if r.returncode != 0:
        sys.exit(f"phone: {r.stderr.strip()}")
    data = json.loads(r.stdout)
    if args.json:
        with open(args.json, "w") as f:
            json.dump(data, f)

    print(f"Denial frame times, 144 Hz (budget {VSYNC_US / 1000:.2f} ms), "
          f"{args.runs} run(s) each; ms")
    head = (f"{'scenario':14} {'frames':>6} {'fps':>5} {'skipped':>9} {'missed':>9}  "
            f"{'build p50/90/99':>17}  {'raster p50/90/99':>17}  "
            f"{'total p50/90/95/99':>22}")
    print(head)
    print("-" * len(head))
    for name, runs in data.items():
        s = summarize(runs)
        print(f"{name:14} {s['frames']:6d} {s['fps']:5.0f} "
              f"{s['skipped']:4d} {s['skipped_pct']:3.0f}% "
              f"{s['missed']:4d} {s['missed_pct']:3.0f}%  "
              f"{s['build_p50']:5.1f}{s['build_p90']:6.1f}{s['build_p99']:6.1f}  "
              f"{s['raster_p50']:5.1f}{s['raster_p90']:6.1f}{s['raster_p99']:6.1f}  "
              f"{s['total_p50']:5.1f}{s['total_p90']:6.1f}{s['total_p95']:6.1f}"
              f"{s['total_p99']:6.1f}" + ("  OVERFLOW" if s["overflow"] else ""))
    print()
    print("EvolutionX on this phone (gfxinfo total frame time, ms):")
    for app, v in ANDROID.items():
        print(f"  {app:10} p50 {v['p50']}  p90 {v['p90']}  p95 {v['p95']}  "
              f"p99 {v['p99']}  janky {v['janky']}")


if __name__ == "__main__":
    main()
