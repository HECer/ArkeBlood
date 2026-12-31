"""Assemble and verify the private Windows x64 development bundle."""
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).absolute().parent
NOTICES = ("LICENSE", "NOTICE", "TRADEMARK.md", "THIRD_PARTY_LICENSES.md", "THIRD_PARTY_NOTICES.md")
PINS = {
    "LICENSE": "B1FE69AFE2F6FE0884EFC8936DAB69BBDF3A319B3828A965EE1304FBD6A60021",
    "THIRD-PARTY-NOTICES.md": "0920DAC6E3C806E9D752E8CE3A78FA1B67DB77AD0DD921880F85CD349963D9D5",
    "UNICODE-LICENSE.txt": "E7A93B009565CFCE55919A381437AC4DB883E9DA2126FA28B91D12732BC53D96",
    "blood.exe": "580804F535EC219689EB722B37F3D7E0C6D2265040B2DC7744290341782568A4",
    "package.lock": "E481C92CB4A962EC0645BF0BC85E7BC2D1AA3DDF79D8B2C37D6608A65F852603"
}
ARCHIVE = "ArkeBlood-dev-windows-x64.zip"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def check_path(path, directory=False):
    for item in (*reversed(path.parents), path):
        info = item.lstat()
        expected = stat.S_ISDIR if directory or item != path else stat.S_ISREG
        if not expected(info.st_mode) or info.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT:
            raise ValueError(f"Unexpected link or file type at {item}")


def read(path):
    check_path(path)
    return path.read_bytes()


def pinned(here, compiler):
    result = {}
    for name, digest in PINS.items():
        if name == "package.lock":
            source = here / name
        elif name == "blood.exe":
            source = compiler
        else:
            source = compiler.parent.parent / name
        data = read(source)
        if sha(data).upper() != digest:
            raise ValueError(f"Unreviewed input at {source}")
        if name not in ("package.lock", "blood.exe"):
            result["Blood/" + name] = data
    return result


def executable(data):
    if data[:2] == b"MZ" and len(data) >= 64:
        offset, = struct.unpack_from("<I", data, 60)
        if 64 <= offset <= len(data) - 26 and data[offset:offset+6] == b"PE\0\0\x64\x86":
            if data[offset+24:offset+26] == b"\x0b\x02":
                return data
    raise ValueError("Expected Windows x64 PE32+ executable")


def sums(files):
    return "".join(f"{sha(files[name])}  {name}\n" for name in sorted(files)).encode()


def inputs(revision):
    if not re.fullmatch("[0-9a-f]{40}", revision):
        raise ValueError("Expected full commit ID")
    files = pinned(HERE, Path(shutil.which("blood.exe")).absolute())
    files.update({name: read(HERE.parent / name) for name in NOTICES})
    files["README.txt"] = read(HERE / "PORTABLE.txt")
    files["ArkeBlood.exe"] = executable(read(HERE / "explorer.exe"))
    files["arke-list.exe"] = executable(read(HERE / "arke.exe"))
    metadata = dict(commit=revision, blood="0.0.26", target="windows-x86_64",
                    lock_sha256=PINS["package.lock"].lower(), compiler_sha256=PINS["blood.exe"].lower())
    files["build.json"] = (json.dumps(metadata, sort_keys=True, indent=2) + "\n").encode()
    files["SHA256SUMS"] = sums(files)
    return files


def bundle(files):
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w") as archive:
        for name in sorted(files):
            info = zipfile.ZipInfo(name)
            info.create_system = 0
            info.external_attr = 32
            archive.writestr(info, files[name], compress_type=zipfile.ZIP_DEFLATED, compresslevel=6)
    pair = {ARCHIVE: output.getvalue()}
    pair[ARCHIVE + ".sha256"] = sums(pair)
    return pair


def verify(pair, files):
    if pair != bundle(files):
        raise ValueError("Unexpected archive bytes or checksum")
    with zipfile.ZipFile(io.BytesIO(pair[ARCHIVE])) as archive:
        if archive.namelist() != sorted(files):
            raise ValueError("Unexpected archive members")
        for name, data in files.items():
            if archive.read(name) != data:
                raise ValueError(f"Damaged member {name}")
        if archive.read("SHA256SUMS") != sums({k:v for k,v in files.items() if k != "SHA256SUMS"}):
            raise ValueError("Invalid manifest")


def write(path, data):
    with path.open("xb") as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())


def read_pair(folder):
    check_path(folder, directory=True)
    names = {ARCHIVE, ARCHIVE + ".sha256"}
    if {p.name for p in folder.iterdir()} != names:
        raise ValueError(f"Incomplete or unexpected package at {folder}")
    return {name: read(folder / name) for name in names}


def publish(dist, revision, pair):
    if os.name != "nt":
        raise RuntimeError("Requires Windows no-replace rename")
    dist.mkdir(exist_ok=True)
    check_path(dist, directory=True)
    final = dist / f"ArkeBlood-{revision}-{sha(pair[ARCHIVE])[:16]}"
    stage = Path(tempfile.mkdtemp(dir=dist, prefix=".staging-"))
    try:
        for name, data in pair.items():
            write(stage / name, data)
        if read_pair(stage) != pair:
            raise ValueError(f"Staging failed at {stage}")
        try:
            stage.rename(final)
        except FileExistsError:
            if read_pair(final) != pair:
                raise ValueError(f"Package conflict at {final}")
        else:
            stage = None
    finally:
        if stage is not None:
            check_path(stage, directory=True)
            for path in stage.iterdir():
                if path.name not in pair or read(path) != pair[path.name]:
                    raise RuntimeError(f"Inspect retained stage at {stage}")
                path.unlink()
            stage.rmdir()
    return final / ARCHIVE


def smoke(work, files, pair):
    folder = work / "Arke 資料"
    folder.mkdir()
    with zipfile.ZipFile(io.BytesIO(pair[ARCHIVE])) as archive:
        for name in files:
            path = folder / name
            path.parent.mkdir(exist_ok=True)
            write(path, archive.read(name))
            if read(path) != files[name]:
                raise ValueError(f"Extraction failed at {path}")
    cwd, fixture = work / "empty", work / "測試 folder"
    cwd.mkdir()
    fixture.mkdir()
    (fixture / "Zebra").mkdir()
    for name in ("File10.txt", "file2.TXT", "報告.txt"):
        (fixture / name).touch()
    system = Path(os.environ["SystemRoot"])
    env = dict(os.environ, PATH=f"{system / 'System32'};{system}")
    result = subprocess.run([folder / "arke-list.exe", "--list", fixture], env=env, cwd=cwd,
                            creationflags=subprocess.CREATE_NO_WINDOW, check=True, timeout=30,
                            capture_output=True, encoding="utf-8")
    if result.stdout.splitlines() != ["Zebra/", "file2.TXT", "File10.txt", "報告.txt"]:
        raise ValueError("Packaged listing mismatch")


def main():
    from bench_startup import private_desktop
    private_desktop()
    mode, *args = sys.argv[1:]
    if mode == "preflight":
        pinned(HERE, Path(shutil.which("blood.exe")).absolute())
        return
    revision, root, *dest = args
    work = Path(root).resolve(strict=True)
    files = inputs(revision)
    folder = work / "package"
    if mode == "build":
        folder.mkdir()
        for name, data in bundle(files).items():
            write(folder / name, data)
    pair = read_pair(folder)
    verify(pair, files)
    if mode == "build":
        smoke(work, files, pair)
    elif mode == "publish":
        print(publish(Path(dest[0]), revision, pair))
    elif mode != "verify":
        raise ValueError(mode)
    print(mode, revision, sha(pair[ARCHIVE]), flush=True)


if __name__ == "__main__":
    main()
