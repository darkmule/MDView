#!/bin/bash
# Benchmark MDView open, reload and Edit Source timings.
#
#   scripts/bench.sh [runs]        default 12 runs per case
#
# Uses the installed /Applications/MDView.app. Turns on the app's timing log
# (defaults key MDViewBenchmark, see Sources/MDView/Bench.swift) for the run and
# turns it off again afterwards. Test files are generated in build/bench/:
#   tiny.md   one heading and a line
#   test.md   a copy of samples/test.md
#   large.md  ~1 MB with many fenced code blocks and tables
#
# Cases:
#   cold    quit MDView, `open file.md` (the double-click route), until first paint
#   warm    MDView already running, `open file.md`, until first paint (window closed between runs)
#   reload  file open, append a line, until the re-render is painted
#   toggle  Edit Source on and off on large.md, until the new view is on screen
# Times are from just before `open` (or the file write) to the page reporting it has painted.
set -euo pipefail
cd "$(dirname "$0")/.."
MODE=all
if [[ "${1:-}" == "ab" ]]; then MODE=ab; FEATURE="$2"; RUNS="${3:-12}"; else RUNS="${1:-12}"; fi
DIR="$PWD/build/bench"
LOG="$DIR/bench.log"
mkdir -p "$DIR"

python3 - "$DIR" <<'EOF'
import sys, random
d = sys.argv[1]
open(f"{d}/tiny.md", "w").write("# Tiny\n\nJust a line.\n")
open(f"{d}/test.md", "w").write(open("samples/test.md").read())
random.seed(1)
langs = ["swift", "python", "javascript", "bash", "json", "go", "rust", "css"]
code = {
  "swift": 'struct Item {\n    let name: String\n    func greet() -> String { "Hello, \\(name)!" }\n}\n',
  "python": 'def fib(n):\n    a, b = 0, 1\n    for _ in range(n):\n        a, b = b, a + b\n    return a\n',
  "javascript": 'const sum = (xs) => xs.reduce((a, b) => a + b, 0);\nconsole.log(sum([1, 2, 3]));\n',
  "bash": 'for f in *.md; do\n  echo "$f" | tr a-z A-Z\ndone\n',
  "json": '{\n  "name": "mdview",\n  "version": 1,\n  "tags": ["a", "b"]\n}\n',
  "go": 'func main() {\n    for i := 0; i < 3; i++ {\n        fmt.Println(i)\n    }\n}\n',
  "rust": 'fn main() {\n    let v: Vec<i32> = (1..10).collect();\n    println!("{:?}", v);\n}\n',
  "css": '.markdown-body {\n  max-width: 900px;\n  margin: 0 auto;\n}\n',
}
parts, i = [], 0
while sum(len(p) for p in parts) < 1_000_000:
    i += 1
    parts.append(f"## Section {i}\n\nParagraph {i} with *emphasis*, **bold**, `code` and a [link](other.md). "
                 "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor.\n\n")
    l = langs[i % len(langs)]
    parts.append(f"```{l}\n{code[l] * 3}```\n\n")
    if i % 3 == 0:
        parts.append("| Name | Value | Notes |\n| --- | ---: | --- |\n" +
                     "".join(f"| row {r} | {r * i} | note {r} |\n" for r in range(8)) + "\n")
    if i % 5 == 0:
        parts.append("- [x] done item\n- [ ] open item\n  - nested item\n\n")
open(f"{d}/large.md", "w").write("".join(parts))
EOF

defaults write com.markduell.MDView MDViewBenchmark -string "$LOG"
trap 'defaults delete com.markduell.MDView MDViewBenchmark 2>/dev/null || true; defaults delete com.markduell.MDView MDViewBenchOff 2>/dev/null || true' EXIT

python3 - "$DIR" "$LOG" "$RUNS" "$MODE" "${FEATURE:-}" <<'EOF'
import os, sys, time, subprocess, statistics
d, log, runs, mode, feature = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5]

def osa(s):
    return subprocess.run(["osascript", "-e", s], capture_output=True, text=True).stdout.strip()

def running():
    return subprocess.run(["pgrep", "-x", "MDView"], capture_output=True).returncode == 0

def quit_app():
    osa('tell application "MDView" to quit')
    for _ in range(100):
        if not running(): break
        time.sleep(0.05)
    time.sleep(0.4)

def lines():
    try:
        with open(log) as f:
            return [l.split(" ", 2) for l in f.read().splitlines() if l.strip()]
    except FileNotFoundError:
        return []

class Timeout(Exception): pass
skipped = {}

def wait_for(event, after_count=0, timeout=10):
    end = time.time() + timeout
    while time.time() < end:
        ls = lines()
        for l in ls[after_count:]:
            if l[1] == event: return l, ls
        time.sleep(0.005)
    raise Timeout(event)

def close_window(name):
    osa(f'tell application "System Events" to tell process "MDView" to click (first button of window "{name}" whose subrole is "AXCloseButton")')
    for _ in range(100):
        if name not in osa('tell application "System Events" to tell process "MDView" to get name of every window'): return
        time.sleep(0.05)

def stats(xs):
    xs = sorted(xs); p90 = xs[min(len(xs) - 1, int(round(0.9 * len(xs) + 0.5)) - 1)]
    return statistics.median(xs), p90

def phases(t0, ls):
    first = {}
    for t, ev, *rest in ls:
        if ev not in first: first[ev] = (float(t) - t0) * 1000
        if ev == "painted" and rest and rest[0].startswith("complete") and "complete" not in first:
            first["complete"] = (float(t) - t0) * 1000
    return first

results = {}
def report(name, totals, ph=None):
    m, p = stats(totals)
    results[name] = (m, p)
    extra = ""
    if ph:
        keys = ["processStart", "main", "didFinishLaunching", "docRead", "windowShown", "webCommitted", "templateLoaded", "renderDone", "painted", "complete"]
        extra = "  phases(median ms): " + " ".join(f"{k}={statistics.median(v):.0f}" for k in keys if (v := [x[k] for x in ph if k in x]))
    sk = f", {skipped[name]} timed out" if skipped.get(name) else ""
    print(f"{name:22s} median {m:7.1f} ms   p90 {p:7.1f} ms   (n={len(totals)}{sk}){extra}", flush=True)

files = ["tiny.md", "test.md", "large.md"]

def set_off(v):
    if v: subprocess.run(["defaults", "write", "com.markduell.MDView", "MDViewBenchOff", "-string", v])
    else: subprocess.run(["defaults", "delete", "com.markduell.MDView", "MDViewBenchOff"], capture_output=True)

if mode == "ab":
    # Alternate runs with the feature on (A) and off (B) so both see the same machine load.
    quit_app(); subprocess.run(["open", f"{d}/tiny.md"]); time.sleep(3)
    for f in ["tiny.md", "test.md", "large.md"]:
        cold = {"on": [], "off": []}
        for i in range(runs):
            for variant in (("on", "off") if i % 2 == 0 else ("off", "on")):
                set_off(feature if variant == "off" else "")
                quit_app(); open(log, "w").close(); t0 = time.time()
                subprocess.run(["open", f"{d}/{f}"])
                try: l, _ = wait_for("painted")
                except Timeout: continue
                cold[variant].append((float(l[0]) - t0) * 1000)
        for v in ("on", "off"): report(f"cold {f} {feature} {v}", cold[v])
    for v in ("on", "off"):
        set_off(feature if v == "off" else ""); quit_app(); open(log, "w").close()
        holder = f"{d}/holder.md"; open(holder, "w").write("# holder\n")
        subprocess.run(["open", holder]); wait_for("painted"); time.sleep(2)
        for f in ["tiny.md", "test.md", "large.md"]:
            totals = []
            for i in range(runs):
                n = len(lines()); t0 = time.time(); subprocess.run(["open", f"{d}/{f}"])
                try: l, _ = wait_for("painted", n)
                except Timeout: close_window(f); continue
                totals.append((float(l[0]) - t0) * 1000); close_window(f); time.sleep(1.8)
            report(f"warm {f} {feature} {v}", totals)
    set_off(""); quit_app()
    raise SystemExit(0)

# One unmeasured launch first: the first launch after installing is slow (signature check, cold caches).
quit_app(); subprocess.run(["open", f"{d}/tiny.md"]); time.sleep(3)

# Cold: app not running.
for f in files:
    totals, ph = [], []
    for i in range(runs):
        quit_app(); open(log, "w").close()
        t0 = time.time()
        subprocess.run(["open", f"{d}/{f}"])
        try: l, ls = wait_for("painted")
        except Timeout: skipped[f"cold {f}"] = skipped.get(f"cold {f}", 0) + 1; continue
        if f == "large.md": time.sleep(1.5); ls = lines()
        totals.append((float(l[0]) - t0) * 1000); ph.append(phases(t0, ls))
    report(f"cold {f}", totals, ph)

# Warm: app running with a holder document open; open, paint, close.
quit_app(); open(log, "w").close()
holder = f"{d}/holder.md"; open(holder, "w").write("# holder\n")
subprocess.run(["open", holder]); wait_for("painted")
for f in files:
    totals, ph = [], []
    for i in range(runs):
        n = len(lines()); t0 = time.time()
        subprocess.run(["open", f"{d}/{f}"])
        try: l, ls = wait_for("painted", n)
        except Timeout: skipped[f"warm {f}"] = skipped.get(f"warm {f}", 0) + 1; close_window(f); continue
        if f == "large.md": time.sleep(1.5); ls = lines()
        totals.append((float(l[0]) - t0) * 1000); ph.append(phases(t0, ls[n:]))
        close_window(f); time.sleep(0.3)
    report(f"warm {f}", totals, ph)

# Reload latency: append a line while the file is open.
for f in ["test.md", "large.md"]:
    path = f"{d}/{f}"; original = open(path).read()
    n = len(lines()); subprocess.run(["open", path]); wait_for("painted", n); time.sleep(0.5)
    totals = []
    for i in range(runs):
        n = len(lines()); t0 = time.time()
        with open(path, "a") as fh: fh.write(f"\nreload line {i}\n")
        try: l, _ = wait_for("painted", n)
        except Timeout: skipped[f"reload {f}"] = skipped.get(f"reload {f}", 0) + 1; continue
        totals.append((float(l[0]) - t0) * 1000); time.sleep(0.3)
    open(path, "w").write(original); time.sleep(0.5)
    close_window(f); time.sleep(0.3)
    report(f"reload {f}", totals)

# Edit Source toggle on the large file.
path = f"{d}/large.md"; n = len(lines()); subprocess.run(["open", path]); wait_for("painted", n); time.sleep(0.5)
to_ed, to_r = [], []
for i in range(runs):
    for bucket in (to_ed, to_r):
        n = len(lines())
        osa('tell application "System Events" to tell process "MDView" to perform action "AXPress" of (first button of toolbar 1 of window "large.md" whose description is "Edit Source")')
        s, ls = wait_for("toggleStart", n); e, ls = wait_for("toggleShown", n)
        bucket.append((float(e[0]) - float(s[0])) * 1000)
        if bucket is to_r and any(l[1] == "renderStart" for l in ls[n:]):
            p, _ = wait_for("painted", n); bucket[-1] = (float(p[0]) - float(s[0])) * 1000
        time.sleep(0.3)
report("toggle to editor large", to_ed)
report("toggle back large", to_r)
close_window("large.md"); close_window("holder.md")

js = [l[2] for l in lines() if l[1] == "painted"][-3:]
print("last JS timings:", *js, sep="\n  ")
print("  (painted = first paint; for chunked renders 'complete' = the whole document is in the page)")
EOF
