"""Faults in a disposable ZIP host only. All output uses real NTFS handles."""
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

from test_interrupted import build_host, copy_package, inject


def build(work):
    copy_package(work)
    native = work / "extract_win.c"
    anchor = "int32_t arke_zip_mark("
    inject(native, anchor, r"""
static int zip_fault(WCHAR mode) {
    WCHAR value[2];
    return GetEnvironmentVariableW(L"ARKE_TEST_ZIP_FAULT", value, 2) == 1 && value[0] == mode;
}
static BOOL write_payload(HANDLE file, const void *data, DWORD size, DWORD *done, OVERLAPPED *ov) {
    static int chunks = 0;
    if (size == 65536 && ++chunks == 2) {
        if (zip_fault(L'S')) return WriteFile(file, data, size/2, done, ov);
        if (zip_fault(L'D')) { SetLastError(ERROR_DISK_FULL); return FALSE; }
        if (zip_fault(L'E')) { SetLastError(ERROR_WRITE_FAULT); return FALSE; }
    }
    return WriteFile(file, data, size, done, ov);
}
""" + anchor)
    anchor = "if (level != 3 && level != 4) return 0;"
    inject(native, anchor, anchor + '\n    if (zip_fault(L\'M\') && !wcscmp(name,L"data.bin")) return 0;')
    inject(native, "WriteFile((HANDLE)(uintptr_t)file,data,", "write_payload((HANDLE)(uintptr_t)file,data,")
    anchor = "FILE_DISPOSITION_INFO del = {TRUE};"
    inject(native, anchor, anchor + """
    static int failed_dir = 0;
    if (zip_fault(L'F') && !failed_dir && regular(h,1)) {
        failed_dir = 1;
        CloseHandle(h);
        return 0;
    }""")
    anchor = "pos = end"
    inject(work / "extract.blood", anchor, anchor + """
        if node.name == "stop.bin" { stop.store(true, .Release) }""")
    anchor = "if (!h || !safe_leaf(leaf) || !regular(h,0)"
    inject(native, anchor, "if (zip_fault(L'P')) return 0;\n    " + anchor)
    anchor = "if (!value || size>262144 || !ReadFile"
    inject(native, anchor, "if (zip_fault(L'R')) return 0;\n    " + anchor)
    anchor = "if (!safe_leaf(name)) return 0;"
    inject(native, anchor, "if (zip_fault(L'N')) return 0;\n    " + anchor)
    anchor = "if (level != 3 && level != 4) return 0;"
    inject(native, anchor, "if (zip_fault(L'Z')) return 0;\n    " + anchor)
    anchor = "progress.store(done+pos, .Release)"
    inject(work / "pack_writer.blood", anchor, anchor + """
        if path == "資料/stop.bin" { stop.store(true, .Release) }""")
    return build_host(work, "arke.extract_test.main")


def check(work, exe, mode, reason, keep_partial):
    archive = work / f"{mode}-{keep_partial}.zip"
    target = Path(str(archive) + ".extracted")
    member = "資料/inner/" + ("stop.bin" if mode == "C" else "data.bin")
    data = bytes(range(256)) * 513
    with zipfile.ZipFile(archive, "x", zipfile.ZIP_DEFLATED) as z:
        z.writestr("complete", b"first")
        z.writestr(member, data)
        z.writestr("later", b"never")
    original = archive.read_bytes()
    env = dict(os.environ, ARKE_TEST_ZIP_FAULT=mode)
    env.pop("ARKE_TEST_DISCARD_FAILURE", None)
    if keep_partial:
        env["ARKE_TEST_DISCARD_FAILURE"] = "1"
        reason += ", incomplete file cleanup failed"
    proc = subprocess.run([exe, archive], input=b"\x01", capture_output=True, timeout=30,
                          creationflags=subprocess.CREATE_NO_WINDOW, check=True, env=env)
    count = 2 if mode == "F" else 1
    affected = "資料/inner" if mode == "F" else member
    files = "1 file" if count == 1 else f"{count} files"
    expected = f"{reason} at {affected}. Kept {files} in {target}"
    lines = proc.stdout.decode().splitlines()
    assert lines == ["Ready", expected], (lines, expected)
    assert archive.read_bytes() == original
    assert (target / "complete").read_bytes() == b"first"
    assert not (target / "later").exists()
    output = target / member
    assert output.parent.is_dir()
    if keep_partial or mode == "F":
        length = {"S": 98304, "D": 65536, "E": 65536, "C": 65536, "M": 0, "F": len(data)}[mode]
        assert output.read_bytes() == data[:length]
        if mode != "M":
            assert b"ZoneId=3" in Path(str(output) + ":Zone.Identifier").read_bytes()
    else:
        assert not output.exists()


def check_creation(work, exe, mode, keep):
    base = work / f"ArkePack-{mode}-{keep}"
    source = base / "資料"
    source.mkdir(parents=True)
    payload = bytes(range(256)) * 513
    member = source / ("stop.bin" if mode == "C" else "data.bin")
    member.write_bytes(payload)
    (base / "note.txt").write_bytes(b"abc")
    env = dict(os.environ, ARKE_TEST_ZIP_FAULT=mode)
    env.pop("ARKE_TEST_DISCARD_FAILURE", None)
    if keep:
        env["ARKE_TEST_DISCARD_FAILURE"] = "1"
    proc = subprocess.run([exe, "--pack", base], input=b"\x01", capture_output=True,
                          timeout=30, creationflags=subprocess.CREATE_NO_WINDOW, check=True, env=env)
    lines = proc.stdout.decode().splitlines()
    assert lines[0] == f"Ready {base.name}.zip" and lines[1].startswith("Failed "), (mode, lines)
    assert not list(base.glob("*.zip")) and member.read_bytes() == payload
    stage = base / "Arke-1.zip.partial"
    assert stage.exists() == keep and ("Cleanup failed" in lines[1]) == keep
    if keep and mode != "Z":
        assert b"ZoneId=3" in Path(str(stage) + ":Zone.Identifier").read_bytes()


with tempfile.TemporaryDirectory(prefix="ArkeZipFaults-") as directory:
    work = Path(directory).resolve()
    executable = build(work)
    for mode in "SDERPNZC":
        for keep in (False, True):
            check_creation(work, executable, mode, keep)
    print("16 ZIP creation faults and cleanup checks passed")
    for mode, reason in [("S", "Short write"), ("D", "Disk full"), ("E", "Write failed"),
                         ("M", "Cannot mark download"), ("C", "Stopped"), ("F", "Folder close failed")]:
        check(work, executable, mode, reason, False)
        if mode != "F":
            check(work, executable, mode, reason, True)
    # With no subfolders the first directory closed is the output root.
    archive = work / "root.zip"
    with zipfile.ZipFile(archive, "x") as z:
        z.writestr("complete", b"first")
    proc = subprocess.run([executable, archive], input=b"\x01", capture_output=True, timeout=30,
                          creationflags=subprocess.CREATE_NO_WINDOW, check=True,
                          env=dict(os.environ, ARKE_TEST_ZIP_FAULT="F"))
    target = work / "root.zip.extracted"
    assert proc.stdout.decode().splitlines() == ["Ready", f"Output folder close failed. Kept 1 file in {target}"]
    assert (target / "complete").read_bytes() == b"first"
print("12 ZIP write, cancellation and cleanup fault cases passed")
