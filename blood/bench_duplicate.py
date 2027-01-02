"""Time same-parent clipboard retries in two disposable release hosts."""
import shutil
import statistics
import subprocess
import tempfile
from pathlib import Path

from test_clipboard import prepare
from test_interrupted import inject


def build(work, base):
    host = work / "paste_host.blood"
    shutil.copyfile(base / "tests/paste_host.txt", host)
    inject(host, "std.sys.Stdio, std.sys.Env", "std.sys.Stdio, std.sys.Env, std.sys.Clock")
    inject(host, "        perform_plan(", "        let started = std.time.wall_ns()\n        perform_plan(")
    inject(host, "        if plan.moving", "        let elapsed = std.time.wall_ns() - started\n"
           '        std.sys.Stdio.write_out("$elapsed\\n")?\n        if plan.moving')
    source = work / "duplicate.blood"
    for variant in ("pinned", "reopen"):
        if variant == "reopen":
            # Move only the verified handle lifetime inside the candidate loop.
            code = source.read_text(encoding="utf-8")
            start = code.index("    let state = proof.words.clone()")
            end = code.index("    let directory = state[9]", start)
            acquire = code[start:end]
            inject(source, acquire, "")
            inject(source, "let directory = state[9]", "let directory = proof.words[9]")
            anchor = "        let leaf = std.sys.utf8_to_utf16_nul(target)"
            inject(source, anchor, acquire + anchor)
        subprocess.run(["blood", "build", "arke.paste_test.main", "--release", "-o", variant + ".exe"],
                       cwd=work, check=True, timeout=360, creationflags=subprocess.CREATE_NO_WINDOW)


def measure(work, collisions):
    folder = work.resolve() / f"case-{collisions}"
    folder.mkdir()
    inputs = [folder / "a.txt", folder / "b.txt"]

    def sibling(item, number):
        suffix = "" if number == 1 else f" ({number})"
        return folder / f"{item.stem} - Copy{suffix}.txt"

    for item in inputs:
        item.write_bytes(item.name.encode())
        for n in range(1, collisions + 1):
            sibling(item, n).write_bytes(b"occupied")
    samples = {"reopen": [], "pinned": []}
    for run in range(11):
        for name in list(samples)[::1 if run % 2 else -1]:
            result = subprocess.run([work / f"{name}.exe", *inputs, folder, "skip"], check=True,
                                    cwd=work, timeout=60, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
            elapsed, report = result.stdout.decode().splitlines()
            assert report.strip() == "2 0 0 true", report
            if run:
                samples[name].append(int(elapsed) / 1e6)
            for item in inputs:
                output = sibling(item, collisions + 1)
                assert output.is_file() and not output.is_symlink() and output.read_bytes() == item.name.encode()
                output.unlink()
    for name, times in samples.items():
        print(f"{collisions} {name} median_ms={statistics.median(times):.3f} range={min(times):.3f}-{max(times):.3f}")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="ArkeDuplicates-") as directory:
        work = Path(directory)
        base = prepare(work)
        build(work, base)
        for count in (0, 10, 100):
            measure(work, count)
