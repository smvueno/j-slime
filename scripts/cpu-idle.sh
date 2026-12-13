#!/bin/zsh
# Measures Slime's own CPU while he sits. 0.5% of one core for 60 seconds
# is 0.3 seconds of CPU time. Activity Monitor's decaying percent is not used.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Slime.app"
LOG=/tmp/slime-cpu.log
SECONDS_EACH="${1:-60}"
RUNS="${2:-3}"

if [[ ! -d "$APP" ]]; then
  echo "Missing $APP. Run scripts/make-app.sh first." >&2
  exit 1
fi

osascript -e 'tell application "Slime" to quit' >/dev/null 2>&1 || true
sleep 1
rm -f "$LOG"

python3 - << 'PY'
import ctypes
cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
class CGPoint(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]
cg.CGEventCreate.restype = ctypes.c_void_p
cg.CGEventCreate.argtypes = [ctypes.c_void_p]
cg.CGEventGetLocation.restype = CGPoint
cg.CGEventGetLocation.argtypes = [ctypes.c_void_p]
cg.CGWarpMouseCursorPosition.argtypes = [CGPoint]
loc = cg.CGEventGetLocation(cg.CGEventCreate(None))
open("/tmp/slime-cpu-mouse", "w").write(f"{loc.x} {loc.y}\n")
# Top of the main display, away from the Dock.
cg.CGWarpMouseCursorPosition(CGPoint(80, 40))
PY

open "$APP" --args --cpu-log
sleep 2
PID="$(pgrep -x Slime | head -1 || true)"
if [[ -z "${PID}" ]]; then
  echo "Slime did not stay running." >&2
  exit 1
fi
echo "Slime pid $PID. Waiting 8s for him to sit, then ${RUNS} x ${SECONDS_EACH}s."
sleep 8

python3 - "$PID" "$SECONDS_EACH" "$RUNS" "$LOG" << 'PY'
import ctypes, sys, time, os
pid = int(sys.argv[1])
span = float(sys.argv[2])
runs = int(sys.argv[3])
log_path = sys.argv[4]

libproc = ctypes.CDLL("/usr/lib/libproc.dylib")

class RUsage(ctypes.Structure):
    _fields_ = [
        ("ri_uuid", ctypes.c_uint8 * 16),
        ("ri_user_time", ctypes.c_uint64),
        ("ri_system_time", ctypes.c_uint64),
        ("ri_pkg_idle_wkups", ctypes.c_uint64),
        ("ri_interrupt_wkups", ctypes.c_uint64),
        ("ri_pageins", ctypes.c_uint64),
        ("ri_wired_size", ctypes.c_uint64),
        ("ri_resident_size", ctypes.c_uint64),
        ("ri_phys_footprint", ctypes.c_uint64),
        ("ri_proc_start_abstime", ctypes.c_uint64),
        ("ri_proc_exit_abstime", ctypes.c_uint64),
        ("ri_child_user_time", ctypes.c_uint64),
        ("ri_child_system_time", ctypes.c_uint64),
        ("ri_child_pkg_idle_wkups", ctypes.c_uint64),
        ("ri_child_interrupt_wkups", ctypes.c_uint64),
        ("ri_child_pageins", ctypes.c_uint64),
        ("ri_diskio_bytesread", ctypes.c_uint64),
        ("ri_diskio_byteswritten", ctypes.c_uint64),
    ]

def cpu_ns():
    info = RUsage()
    rc = libproc.proc_pid_rusage(pid, 0, ctypes.byref(info))
    if rc != 0:
        raise SystemExit(f"proc_pid_rusage failed ({rc})")
    return info.ri_user_time + info.ri_system_time

def read_log():
    if not os.path.exists(log_path):
        return ""
    with open(log_path) as handle:
        return handle.read()

for index in range(1, runs + 1):
    mark = len(read_log())
    start = cpu_ns()
    time.sleep(span)
    used = (cpu_ns() - start) / 1e9
    percent = used / span * 100
    fresh = read_log()[mark:]
    lines = [line for line in fresh.splitlines() if line.startswith("clip=")]
    physics = sum(int(part.split("=")[1]) for line in lines for part in line.split() if part.startswith("physics="))
    presents = sum(int(part.split("=")[1]) for line in lines for part in line.split() if part.startswith("presents="))
    sleeps = sum(1 for line in lines if "budget=sleep" in line)
    moving = sum(1 for line in lines if "budget=animate-30" in line)
    live = sum(1 for line in lines if "budget=animate-60" in line)
    print(
        f"run {index}: {percent:.3f}% of one core "
        f"({used:.3f}s CPU / {span:.0f}s) "
        f"lines={len(lines)} physics={physics} presents={presents} "
        f"sleep={sleeps}s moving={moving}s live={live}s"
    )
PY

echo "Pointer near him, above the Dock, for 20s (eyes may follow; not the 0.5% target)."
python3 - "$PID" "$LOG" << 'PY'
import ctypes, os, sys, time
pid = int(sys.argv[1])
log_path = sys.argv[2]
cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
class CGPoint(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]
class CGSize(ctypes.Structure):
    _fields_ = [("width", ctypes.c_double), ("height", ctypes.c_double)]
class CGRect(ctypes.Structure):
    _fields_ = [("origin", CGPoint), ("size", CGSize)]
cg.CGMainDisplayID.restype = ctypes.c_uint32
cg.CGDisplayBounds.restype = CGRect
cg.CGDisplayBounds.argtypes = [ctypes.c_uint32]
cg.CGWarpMouseCursorPosition.argtypes = [CGPoint]
bounds = cg.CGDisplayBounds(cg.CGMainDisplayID())
# Above the Dock, close enough for the eyes, not inside the hop zone.
cg.CGWarpMouseCursorPosition(CGPoint(bounds.size.width / 2, bounds.size.height - 220))
time.sleep(1)
libproc = ctypes.CDLL("/usr/lib/libproc.dylib")
class RUsage(ctypes.Structure):
    _fields_ = [
        ("ri_uuid", ctypes.c_uint8 * 16),
        ("ri_user_time", ctypes.c_uint64),
        ("ri_system_time", ctypes.c_uint64),
        ("ri_pkg_idle_wkups", ctypes.c_uint64),
        ("ri_interrupt_wkups", ctypes.c_uint64),
        ("ri_pageins", ctypes.c_uint64),
        ("ri_wired_size", ctypes.c_uint64),
        ("ri_resident_size", ctypes.c_uint64),
        ("ri_phys_footprint", ctypes.c_uint64),
        ("ri_proc_start_abstime", ctypes.c_uint64),
        ("ri_proc_exit_abstime", ctypes.c_uint64),
        ("ri_child_user_time", ctypes.c_uint64),
        ("ri_child_system_time", ctypes.c_uint64),
        ("ri_child_pkg_idle_wkups", ctypes.c_uint64),
        ("ri_child_interrupt_wkups", ctypes.c_uint64),
        ("ri_child_pageins", ctypes.c_uint64),
        ("ri_diskio_bytesread", ctypes.c_uint64),
        ("ri_diskio_byteswritten", ctypes.c_uint64),
    ]
def cpu_ns():
    info = RUsage()
    if libproc.proc_pid_rusage(pid, 0, ctypes.byref(info)) != 0:
        raise SystemExit("proc_pid_rusage failed")
    return info.ri_user_time + info.ri_system_time
mark = os.path.getsize(log_path) if os.path.exists(log_path) else 0
start = cpu_ns()
time.sleep(20)
used = (cpu_ns() - start) / 1e9
text = open(log_path).read()[mark:] if os.path.exists(log_path) else ""
lines = [line for line in text.splitlines() if line.startswith("clip=")]
presents = sum(int(part.split("=")[1]) for line in lines for part in line.split() if part.startswith("presents="))
physics = sum(int(part.split("=")[1]) for line in lines for part in line.split() if part.startswith("physics="))
print(f"near: {used/20*100:.3f}% of one core, physics={physics}, presents={presents} over {len(lines)}s")
PY

python3 - << 'PY'
import ctypes
cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
class CGPoint(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]
cg.CGWarpMouseCursorPosition.argtypes = [CGPoint]
raw = open("/tmp/slime-cpu-mouse").read().split()
cg.CGWarpMouseCursorPosition(CGPoint(float(raw[0]), float(raw[1])))
PY

echo "Pointer restored. Log: $LOG"
