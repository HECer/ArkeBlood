"""Compare fresh Windows processes on a private desktop with the Rust CI fixture."""
import ctypes as win
from ctypes import wintypes
from contextlib import contextmanager
import os
from pathlib import Path
import re
from statistics import median
import subprocess
import sys
import tempfile
import time


HERE = Path(__file__).resolve().parent
BLOOD = HERE / "startup_bench.exe"
RUST = HERE.parent / ".git/arke-baseline-00edfa53/target/release/arke.exe"
ROUNDS = 6


def private_desktop():
    name = os.environ.get("ARKE_TEST_DESKTOP", "")
    handle = win.windll.user32.GetThreadDesktop
    handle.restype = wintypes.HANDLE
    current = handle(win.windll.kernel32.GetCurrentThreadId())
    buf = win.create_unicode_buffer(256)
    needed = wintypes.DWORD()
    if not win.windll.user32.GetUserObjectInformationW(
        wintypes.HANDLE(current), 2, buf, win.sizeof(buf), win.byref(needed)
    ) or not re.fullmatch(r"ArkeTest-[0-9a-f]{32}", name) or name != buf.value:
        raise RuntimeError("Run via test_background.ps1 on a private desktop")
    return name


def item_name(i):
    n = (i * 2654435761) % 1000000
    stem = (f"Report {n} final.txt", f"img_{n:06}.JPG", f"notes-{n}.md", f"Data{n}")[i % 4]
    return f"{stem}.0-{i}"


@contextmanager
def fixture(count):
    folder = Path(tempfile.mkdtemp(prefix="Arke startup ")).resolve()
    created = 0
    try:
        for i in range(count):
            entry = folder / item_name(i)
            if i % 10 == 0:
                entry.mkdir()
            else:
                entry.touch(exist_ok=False)
            created += 1
        yield folder
    finally:
        if folder.resolve() != folder or folder.is_symlink():
            raise RuntimeError(f"Unexpected fixture root, inspect {folder}")
        for i in range(created):
            entry = folder / item_name(i)
            if i % 10 == 0:
                entry.rmdir()
            else:
                entry.unlink()
        folder.rmdir()


class Counters(win.Structure):
    _fields_ = [("size", wintypes.DWORD), ("faults", wintypes.DWORD),
                ("peak", win.c_size_t), ("rest", win.c_size_t * 7)]


class ResponseProbe:
    """Time WM_NULL on the benchmark PID's own private desktop window."""

    def __init__(self, pid):
        self.pid = pid
        self.window = None
        self.samples = []
        self.next_probe = 0

    def owner(self, hwnd):
        pid = wintypes.DWORD()
        win.windll.user32.GetWindowThreadProcessId(hwnd, win.byref(pid))
        return pid.value == self.pid

    def find(self):
        @win.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
        def visit(value, _):
            hwnd = wintypes.HWND(value)
            rect = wintypes.RECT()
            api = win.windll.user32
            if (self.owner(hwnd) and api.IsWindowVisible(hwnd)
                    and api.GetClientRect(hwnd, win.byref(rect))
                    and rect.right >= 250 and rect.bottom >= 150):
                self.window = hwnd
                return False
            return True

        win.windll.user32.EnumWindows(visit, 0)

    def poll(self):
        if time.monotonic() < self.next_probe:
            return
        if not self.window:
            self.find()
        if self.window and self.owner(self.window):
            result = win.c_size_t()
            start = time.time_ns()
            tick = time.perf_counter_ns()
            ok = win.windll.user32.SendMessageTimeoutW(
                self.window, 0, 0, 0, 1, 1000, win.byref(result)
            )
            elapsed = (time.perf_counter_ns() - tick) / 1e6
            self.samples.append((start, elapsed if ok else None))
        self.next_probe = time.monotonic() + 0.005

    def summary(self, frame, listing):
        if frame == listing:
            return {"messages": 0, "median_ms": None, "worst_ms": None}
        times = [ms for sent, ms in self.samples if frame <= sent < listing]
        if not times or None in times:
            raise RuntimeError(f"No usable response series for {self.pid}: {self.samples}")
        return {"messages": len(times), "median_ms": median(times), "worst_ms": max(times)}


def measure(exe, folder, count, report, mode, response=False):
    # Children inherit the verified driver desktop. Never request a new console.
    private_desktop()
    args = [exe, folder]
    if exe == RUST:
        # Never hand the request to an installed Arke on another desktop.
        args += ["--bench", mode, "--bench-out", report, "--no-resident"]
    elif mode == "list":
        args.append("--list")
    env = dict(os.environ, ARKE_NO_FOLDER_HANDLER="1", ARKE_RENDER_WARP="1",
               BLOOD_UI_FORCE_WARP="1")
    peak = 0
    counters = Counters()
    counters.size = win.sizeof(counters)
    with tempfile.TemporaryFile() as output, tempfile.TemporaryDirectory(prefix="ArkePreferences-") as base:
        root = Path(base)
        if root.is_symlink() or any(root.iterdir()):
            raise RuntimeError("Invalid benchmark profile")
        env["ARKE_BLOOD_TEST_ROOT"] = str(root.resolve(strict=True))
        start = time.time_ns()
        with subprocess.Popen(args, env=env, stdout=output,
                              stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                              creationflags=subprocess.CREATE_NO_WINDOW) as child:
            deadline = time.monotonic() + 90
            probe = ResponseProbe(child.pid) if response else None
            while child.poll() is None:
                if time.monotonic() >= deadline:
                    child.kill()
                    raise TimeoutError(exe)
                if win.windll.psapi.GetProcessMemoryInfo(
                    wintypes.HANDLE(int(child._handle)), win.byref(counters), counters.size
                ):
                    peak = max(peak, counters.peak)
                if probe:
                    probe.poll()
                time.sleep(0.002)
        end = time.time_ns()
        output.seek(0)
        log = output.read().decode("utf-8", errors="replace")
    if child.returncode or (mode == "startup" and not peak):
        raise RuntimeError((exe, child.returncode, peak, log[-500:]))
    text = report.read_text(encoding="utf-8") if exe == RUST else log
    data = dict(re.findall(r"^([a-z_]+): ([0-9.]+)\s*$", text, re.MULTILINE))
    if int(data.get("entries" if mode == "startup" else "items", -1)) != count:
        raise RuntimeError(f"{exe.name} expected {count} entries, got {text[-500:]}")
    if mode == "list":
        unit = "ms" if exe == RUST else "ns"
        scale = 1 if exe == RUST else 1000000
        read = float(data[f"list_enumerate_{unit}"]) / scale
        total = float(data[f"list_total_{unit}"]) / scale
        if not 0 <= read <= total:
            raise ValueError(data)
        return {"enumerate_ms": read, "prepare_sort_ms": total - read, "total_ms": total}
    if exe == RUST:
        if f"path: {folder}" not in text.splitlines() or "mode: Startup" not in text:
            raise ValueError(text[-500:])
        frame, listing = [round(float(data[f"first_{key}_unix_ms"]) * 1e6)
                          for key in ("frame", "listing")]
    else:
        frame, listing = int(data["first_frame_ns"]), int(data["first_listing_ns"])
        if not start <= int(data["ready_ns"]) <= listing:
            raise ValueError(data)
    if not start <= frame <= listing <= end:
        raise ValueError((start, frame, listing, end))
    if probe:
        return probe.summary(frame, listing)
    result = {"frame_ms": (frame - start) / 1e6, "listing_ms": (listing - start) / 1e6,
              "peak_MiB": peak / 1048576}
    if exe != RUST:
        result["ready_ms"] = (int(data["ready_ns"]) - start) / 1e6
        result["after_frame_ms"] = (listing - frame) / 1e6
        if "runner_ns" in data:
            runner, sent, began, finished, ready = (int(data[key + "_ns"]) for key in
                ("runner", "dispatch", "worker_start", "worker_end", "ready"))
            if not (start <= sent <= began <= finished <= ready <= listing and start <= runner <= frame):
                raise ValueError(data)
            result.update(dispatch_ms=(sent - start) / 1e6, queue_ms=(began - sent) / 1e6,
                          worker_ms=(finished - began) / 1e6, handoff_ms=(ready - finished) / 1e6,
                          display_ms=(listing - ready) / 1e6, runner_ms=(frame - runner) / 1e6,
                          worker_after_frame_ms=(finished - frame) / 1e6)
            if "opened_ns" in data:
                opened = int(data["opened_ns"])
                if not runner <= opened <= frame:
                    raise ValueError(data)
                result["open_ms"] = (opened - runner) / 1e6
    return result


def main(smoke, response):
    private_desktop()
    if smoke:
        probe = ResponseProbe(0)
        probe.samples = [(9, 7), (10, 2), (11, 4), (12, None)]
        if probe.summary(10, 10) != {"messages": 0, "median_ms": None, "worst_ms": None}:
            raise AssertionError("A first-frame listing has no response interval")
        if probe.summary(10, 12) != {"messages": 2, "median_ms": 3, "worst_ms": 4}:
            raise AssertionError("Only messages in the loading interval count")
    # An elevated Rust launch can delegate to the unelevated desktop shell
    # before the resident flag takes effect. Never benchmark in that case.
    if not smoke and win.windll.shell32.IsUserAnAdmin():
        raise RuntimeError("Run paired desktop measurements from a non-elevated shell")
    programs = [BLOOD] if smoke else [RUST, BLOOD]
    if not smoke and os.environ.get("ARKE_COMPARE_STARTUP") == "1":
        programs.insert(1, HERE / "startup_before.exe")
    for exe in programs:
        print(exe.name, exe.stat().st_size, "bytes", flush=True)
    counts = [100000] if response else ([128] if smoke else [128, 100000])
    for count in counts:
        with fixture(count) as folder, tempfile.TemporaryDirectory(prefix="Arke reports ") as work:
            # Rust's list mode tops up smaller fixtures. Only use it with 100k.
            modes = ["startup"]
            if not response and (count == 100000 or smoke):
                modes.append("list")
            for mode in modes:
                samples = {exe: [] for exe in programs}
                for trial in range(1 if smoke else ROUNDS + 1):
                    shift = trial % len(programs)
                    order = programs[shift:] + programs[:shift]
                    if trial > 3 and len(programs) == 3:
                        order.reverse()
                    for exe in order:
                        report = Path(work) / f"{mode}-{trial}.txt"
                        sample = measure(exe, folder, count, report, mode, response)
                        if trial or smoke:
                            samples[exe].append(sample)
                for exe, runs in samples.items():
                    for key in runs[0]:
                        values = [sample[key] for sample in runs if sample[key] is not None]
                        if not values:
                            print(count, exe.name, key, "unavailable, listing in first frame", flush=True)
                            continue
                        print(count, exe.name, key, f"{median(values):.2f}", [round(x, 2) for x in values], flush=True)


def verify_listing(exe, folder, count):
    private_desktop()
    result = subprocess.run([exe, folder, "--verify-list"], check=True, timeout=90,
                            capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
    if result.stdout.decode().strip() != f"Verified {count} sorted entries":
        raise ValueError(result.stdout)
    print(result.stdout.decode().strip(), flush=True)


def listing(source):
    private_desktop()
    if win.windll.shell32.IsUserAnAdmin():
        raise RuntimeError("Run paired measurements from a non-elevated shell")
    before, current = source / "before.exe", source / "current.exe"
    programs = [RUST, before, current]
    for exe in programs:
        print(exe.name, exe.stat().st_size, "bytes", flush=True)
    with fixture(100000) as folder:
        verify_listing(current, folder, 100000)
        for mode in ("list", "startup"):
            # Rust list mode exits before app initialization. Only the two
            # Blood builds launch private desktop windows in this experiment.
            variants = programs if mode == "list" else [before, current]
            samples = {exe: [] for exe in variants}
            for trial in range(ROUNDS + 1):
                shift = trial % len(variants)
                order = variants[shift:] + variants[:shift]
                if trial > 3 and len(order) == 3:
                    order.reverse()
                for exe in order:
                    report = source / f"{mode}-{trial}.txt"
                    sample = measure(exe, folder, 100000, report, mode)
                    if trial:
                        samples[exe].append(sample)
            for exe, runs in samples.items():
                for key in runs[0]:
                    values = [sample[key] for sample in runs]
                    print(exe.name, key, f"{median(values):.2f}", [round(x, 2) for x in values], flush=True)


def workspace(source, count=128):
    private_desktop()
    programs = [source / "before.exe", source / "current.exe"]
    samples = {exe: [] for exe in programs}
    with fixture(count) as folder:
        for trial in range(13):
            for exe in programs[:: -1 if trial % 2 else 1]:
                sample = measure(exe, folder, count, None, "startup")
                if trial:
                    samples[exe].append(sample)
    for exe, runs in samples.items():
        for key in runs[0]:
            values = [sample[key] for sample in runs]
            print(count, exe.name, key, f"{median(values):.2f}", [round(x, 2) for x in values], flush=True)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--first-frame":
        for count in (128, 100000):
            workspace(Path(sys.argv[2]), count)
        sys.exit(0)
    if len(sys.argv) == 3 and sys.argv[1] == "--listing":
        listing(Path(sys.argv[2]))
        sys.exit(0)
    if len(sys.argv) == 3 and sys.argv[1] == "--workspace":
        workspace(Path(sys.argv[2]))
        sys.exit(0)
    if sys.argv[1:] not in ([], ["--smoke"], ["--response"]):
        raise SystemExit("Expected --smoke, --response or no arguments")
    main("--smoke" in sys.argv, "--response" in sys.argv)
