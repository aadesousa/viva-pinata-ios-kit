#!/usr/bin/env python3
"""Hold one thread of the running game still, as the phone does with the GPU thread while paused.

Run inside the viva-run container: stall_thread.py <part of the thread's name> <seconds>
With only a number of seconds, prints the load of the busiest threads over that time.
"""
import ctypes, os, sys, time

pid = next(p for p in os.listdir("/proc") if p.isdigit()
           and open(f"/proc/{p}/comm").read().strip() == "viva")


def read_threads():
    threads = {}
    for tid in sorted(os.listdir(f"/proc/{pid}/task"), key=int):
        try:
            stat = open(f"/proc/{pid}/task/{tid}/stat").read()
        except OSError:
            continue  # the thread has just ended
        fields = stat[stat.rindex(")") + 2:].split()
        threads[int(tid)] = (stat[stat.index("(") + 1:stat.rindex(")")],
                             (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK"))
    return threads


threads = read_threads()
if len(sys.argv) < 3:
    window = float(sys.argv[1]) if len(sys.argv) > 1 else 10
    time.sleep(window)
    load = {tid: (100 * (cpu - threads.get(tid, ("", 0))[1]) / window, name)
            for tid, (name, cpu) in read_threads().items()}
    print(f"all threads {sum(l for l, _ in load.values()):.0f}% of a core")
    for tid, (percent, name) in sorted(load.items(), key=lambda t: -t[1][0])[:8]:
        print(f"{tid:6} {name:16} {percent:5.1f}%")
    raise SystemExit

tid = next(t for t, (name, _) in threads.items() if sys.argv[1] in name)
libc = ctypes.CDLL(None, use_errno=True)
libc.ptrace.argtypes = [ctypes.c_long, ctypes.c_long, ctypes.c_void_p, ctypes.c_void_p]
SEIZE, INTERRUPT, DETACH, WALL = 0x4206, 0x4207, 17, 0x40000000
if libc.ptrace(SEIZE, tid, None, None) or libc.ptrace(INTERRUPT, tid, None, None):
    raise OSError(ctypes.get_errno(), "ptrace")
os.waitpid(tid, WALL)
print(f"holding {tid} {threads[tid][0]} for {sys.argv[2]} s", flush=True)
time.sleep(float(sys.argv[2]))
libc.ptrace(DETACH, tid, None, None)
print("released")
