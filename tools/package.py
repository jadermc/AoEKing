"""Build and verify a local development, candidate or public ZIP. Nothing is uploaded."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import io
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
DEV = {"Dev.lua", "Probe.lua"}
LEFT_OUT = {"dev": set(), "public": DEV}
GLOBALS = re.compile(r"AoEKing|BINDING_(HEADER|NAME)_AOEKING|SLASH_AOEKING\d")


def tool(name):
    path = shutil.which(name) or shutil.which(name, path=str(ROOT.parent / ".local"))
    if not path:
        raise SystemExit(f"Could not find {name}. Install Lua 5.1 or put it on PATH.")
    return path


def run(*args, cwd=ROOT):
    env = os.environ.copy()
    env.pop("ONLY", None)
    env.pop("SHARD", None)
    subprocess.run(args, cwd=cwd, check=True, env=env)


def leaks(luac, path):
    """Variables that an addon file writes for the whole game to see although they are not ours by name."""
    code = subprocess.run([luac, "-l", "-p", path], check=True, stdout=subprocess.PIPE, text=True).stdout
    return sorted({name for name in re.findall(r"\bSETGLOBAL\b.*;\s*(\S+)", code) if not GLOBALS.match(name)})


def suite(lua, parts=6):
    """The whole test suite as independent parts side by side (SHARD=i/n)."""
    env = {k: v for k, v in os.environ.items() if k not in ("ONLY", "SHARD")}
    jobs = [subprocess.Popen([lua, "tests/run_tests.lua"], cwd=ROOT, env={**env, "SHARD": f"{i}/{parts}"},
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT) for i in range(1, parts + 1)]
    outputs = [pool.result() for pool in [ThreadPoolExecutor(parts).submit(j.communicate) for j in jobs]]
    for out, _ in outputs:
        sys.stdout.buffer.write(out)
        sys.stdout.flush()
    total = sum(int(re.search(r"(\d+) tests, ", out.decode("utf-8", "replace"))[1]) for out, _ in outputs)
    if any(j.returncode for j in jobs):
        raise SystemExit("Tests failed.")
    print(f"whole suite: {total} tests, 0 failure(s)", flush=True)


def build(flavor):
    lines = (ROOT / "AoEKing.toc").read_text(encoding="utf-8").splitlines()
    lines = [line for line in lines if line.strip() not in LEFT_OUT[flavor]]
    modules = [s.strip() for s in lines if s.strip() and not s.startswith("#")]
    if any(Path(s).name != s or not s.endswith(".lua") for s in modules):
        raise ValueError("Unexpected addon manifest entry.")
    files = modules + ["Bindings.xml", "README.txt", "LICENSE.txt"]
    files += sorted(p.relative_to(ROOT).as_posix() for kind in ("*.tga", "*.jpg")
                    for p in (ROOT / "Media").glob(kind) if p.name != "disc.tga")
    payload = {name: (ROOT / name).read_bytes() for name in files}
    payload["AoEKing.toc"] = ("\n".join(lines) + "\n").encode()
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        for name, data in sorted(payload.items()):
            item = zipfile.ZipInfo("AoEKing/" + name)
            item.create_system = 3
            item.external_attr = 0o100644 << 16
            z.writestr(item, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    return buf.getvalue()


def verify(lua, archive, flavor):
    with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(io.BytesIO(archive)) as z:
        paths = z.namelist()
        if (z.testzip() or len(paths) != len(set(paths))
                or any(not p.startswith("AoEKing/") or p.endswith(".md") for p in paths)
                or any(f"AoEKing/{name}" in paths for name in LEFT_OUT[flavor])):
            raise ValueError("Unexpected archive contents.")
        z.extractall(tmp)
        run(lua, ROOT / "tests/check_package.lua", ROOT / "tests", flavor, cwd=Path(tmp) / "AoEKing")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Test every layout without saving a ZIP.")
    layout = parser.add_mutually_exclusive_group()
    layout.add_argument("--candidate", action="store_true", help="Save a local test copy of the public layout.")
    layout.add_argument("--public", action="store_true", help="Require a release manifest and omit developer modules.")
    opts = parser.parse_args()
    toc = (ROOT / "AoEKing.toc").read_text(encoding="utf-8")
    version = re.search(r"^## Version: ([0-9]+(?:\.[0-9]+){2,3}(?:-beta[0-9]+)?)$", toc, re.M)[1]
    author = re.findall(r"^## Author:[ \t]*(.*)$", toc, re.M)
    if opts.public and (version.startswith("0.4.") or len(author) != 1
                        or author[0].strip().casefold() in {"", "aoe king"}):
        raise SystemExit("Use a confirmed release version and author before creating a public file.")
    if opts.public or opts.candidate:
        notes = (ROOT / "release/curseforge-changelog.md").read_text(encoding="utf-8")
        meta = (ROOT / ".pkgmeta").read_text(encoding="utf-8")
        if not notes.startswith(f"# AoE King {version}\n\n") or not notes.split("\n\n", 1)[1].strip():
            raise SystemExit("Write the public changelog for this version first.")
        if "manual-changelog:\n  filename: release/curseforge-changelog.md\n" not in meta:
            raise SystemExit("Use the public changelog in .pkgmeta.")
    lua, luac = tool("lua5.1"), tool("luac5.1")
    for folder in (ROOT, ROOT / "tests", ROOT / "tools"):
        for path in sorted(folder.glob("*.lua")):
            run(luac, "-p", path)
            if folder == ROOT and leaks(luac, path):
                raise SystemExit(f"{path.name} writes globals: {', '.join(leaks(luac, path))}")
    suite(lua)
    archives = {flavor: build(flavor) for flavor in LEFT_OUT}
    for flavor, archive in archives.items():
        verify(lua, archive, flavor)
    if opts.check:
        return
    archive = archives["public" if opts.public or opts.candidate else "dev"]
    suffix = "-candidate" if opts.candidate else "" if opts.public or version.startswith("0.4.") else "-dev"
    out = ROOT / "dist" / f"AoEKing-{version}{suffix}.zip"
    out.parent.mkdir(exist_ok=True)
    if out.exists():
        if out.read_bytes() != archive:
            raise SystemExit(f"Keeping the different existing file {out}. Check the version.")
    else:
        with out.open("xb") as f:
            f.write(archive)
    print(f"Verified {out}")


if __name__ == "__main__":
    main()
