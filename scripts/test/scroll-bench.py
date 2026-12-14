#!/usr/bin/env python3
"""Repeatable scroll load for frame-timing tests on the NX809J.

Creates a uinput touchscreen with the real panel's ranges, waits for the
compositor to pick it up, then drags up and down in the middle of the
screen for DURATION seconds. Each drag moves at finger speed and holds
still before lifting, so nothing flings: equal up and down drags return a
list to where it started (open the app drawer, not a home page, first).
Usage: sudo scroll-bench.py [duration_s] [distance_px]
"""
import sys, time
from evdev import UInput, InputDevice, ecodes as e, AbsInfo, list_devices

dur = float(sys.argv[1]) if len(sys.argv) > 1 else 30
dist = int(sys.argv[2]) if len(sys.argv) > 2 else 900
real = next(InputDevice(p) for p in list_devices() if InputDevice(p).name == "synaptics_tcm_touch")
caps = dict(real.capabilities(absinfo=True))[e.EV_ABS]
ax = {code: info for code, info in caps}
xmax, ymax = ax[e.ABS_MT_POSITION_X].max, ax[e.ABS_MT_POSITION_Y].max
abs_caps = [(e.ABS_MT_SLOT, AbsInfo(0, 0, 9, 0, 0, 0)),
            (e.ABS_MT_TRACKING_ID, AbsInfo(0, 0, 65535, 0, 0, 0)),
            (e.ABS_MT_POSITION_X, ax[e.ABS_MT_POSITION_X]),
            (e.ABS_MT_POSITION_Y, ax[e.ABS_MT_POSITION_Y]),
            (e.ABS_X, AbsInfo(0, 0, xmax, 0, 0, 0)), (e.ABS_Y, AbsInfo(0, 0, ymax, 0, 0, 0))]
ui = UInput({e.EV_KEY: [e.BTN_TOUCH], e.EV_ABS: abs_caps}, name="nx809j-scroll-bench",
            input_props=[e.INPUT_PROP_DIRECT])
time.sleep(2)
tid = 1

def put(x, y, first=False):
    if first:
        ui.write(e.EV_ABS, e.ABS_MT_SLOT, 0); ui.write(e.EV_ABS, e.ABS_MT_TRACKING_ID, tid)
        ui.write(e.EV_KEY, e.BTN_TOUCH, 1)
    ui.write(e.EV_ABS, e.ABS_MT_POSITION_X, x); ui.write(e.EV_ABS, e.ABS_MT_POSITION_Y, y)
    ui.write(e.EV_ABS, e.ABS_X, x); ui.write(e.EV_ABS, e.ABS_Y, y); ui.syn()

def drag(y0, y1, x, steps=60, step_s=0.008):
    global tid
    put(x, y0, True)
    for i in range(1, steps + 1):
        time.sleep(step_s); put(x, y0 + (y1 - y0) * i // steps)
    time.sleep(0.15)  # hold still: no fling
    ui.write(e.EV_ABS, e.ABS_MT_TRACKING_ID, -1); ui.write(e.EV_KEY, e.BTN_TOUCH, 0); ui.syn()
    tid += 1; time.sleep(0.25)

x, mid = xmax // 2, ymax * 55 // 100
lo, hi = mid + dist // 2, mid - dist // 2
end = time.monotonic() + dur
n = 0
try:
    while time.monotonic() < end:
        drag(lo, hi, x); drag(hi, lo, x); n += 2
finally:
    ui.close()
print(f"{n} drags of {dist} px in {dur:.0f} s")
