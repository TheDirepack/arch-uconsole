#!/usr/bin/env python3
"""Compare native package name coverage; never install or execute packages."""
import argparse
import concurrent.futures
import pathlib
import re
import subprocess
import tarfile
import tempfile

ALARM = ("https://mirrors.dotsrc.org/archlinuxarm/aarch64",
         "https://mirrors.nju.edu.cn/archlinuxarm/aarch64")
STEAM = "https://holo-packages.steamos.cloud/holo-core-aarch64-preview/mash-20251118.3"
BASE = {f"alarm-{r}": [f"{m}/{r}/{r}.db" for m in ALARM]
        for r in ("core", "extra", "alarm", "aur")}
BASE["uconsole-arch"] = ["https://repo.wdk.kr/uconsole-arch/aarch64/uconsole-arch.db"]
BASE.update({f"steam-{r}": [f"{STEAM}/{r}/os/aarch64/{r}.db"]
             for r in ("core", "extra")})
CANDIDATES = {
    "archlinuxcn": [["https://mirror.sjtu.edu.cn/archlinux-cn/aarch64/archlinuxcn.db",
                     "https://mirrors.nju.edu.cn/archlinux-cn/aarch64/archlinuxcn.db",
                     "https://repo.archlinuxcn.org/aarch64/archlinuxcn.db"]],
    "blackarch": [["https://mirror.bg/blackarch/blackarch/os/aarch64/blackarch.db",
                   "https://blackarch.mirror.digitalpacific.com.au/blackarch/blackarch/os/aarch64/blackarch.db"]],
    "arch4edu": [["https://repository.arch4edu.org/aarch64/arch4edu.db",
                  "https://mirrors.nju.edu.cn/arch4edu/aarch64/arch4edu.db"]],
    "7Ji": [["https://github.com/7Ji/archrepo/releases/download/aarch64/7Ji.db"]],
    "arch.bens.haus": [[f"https://arch.bens.haus/repos/{r}/os/aarch64/{r}.db"] for r in ("core", "extra")],
    "martchus": [["https://ftp.f3l.de/~martchus/ownstuff/os/aarch64/ownstuff.db"]],
    "nikarh": [["https://github.com/nikarh/arch-repo/releases/download/repo-aarch64/nikarh.db"]],
    "slsrepo": [["https://arch.slsrepo.com/aarch64/slsrepo.db"]],
}

def read_names(path):
    names = set()
    with tarfile.open(path, "r:*") as archive:
        for member in archive:
            if not member.isfile() or not member.name.endswith("/desc"):
                continue
            data = archive.extractfile(member).read().decode("utf-8")
            name = re.search(r"^%NAME%\n([^\n]+)$", data, re.M)
            arch = re.search(r"^%ARCH%\n([^\n]+)$", data, re.M)
            if name and arch and arch[1] in ("aarch64", "any"):
                names.add(name[1])
    if not names:
        raise ValueError("empty or non-AArch64 package database")
    return names

def fetch_db(urls, directory):
    errors = []
    for url in urls:
        with tempfile.NamedTemporaryFile(dir=directory) as db:
            try:
                subprocess.run(["curl", "--fail", "--silent", "--show-error", "--location",
                                "--retry", "1", "--connect-timeout", "15", "--max-time", "90",
                                "--output", db.name, url], check=True, capture_output=True)
                return read_names(db.name)
            except (OSError, subprocess.CalledProcessError, tarfile.TarError, ValueError) as exc:
                errors.append(f"{url}: {exc}")
    raise RuntimeError("; ".join(errors))

def fetch_group(groups, directory):
    result = set()
    for urls in groups:
        result.update(fetch_db(urls, directory))
    return result

def coverage(baseline, candidates):
    for name, packages in candidates.items():
        others = set().union(*(p for n, p in candidates.items() if n != name))
        yield name, len(packages), len(packages & baseline), len(packages - baseline), len(packages - baseline - others)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=pathlib.Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory, concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        jobs = {name: pool.submit(fetch_group, groups, directory)
                for name, groups in ({k: [v] for k, v in BASE.items()} | CANDIDATES).items()}
        results, errors = {}, {}
        for name, job in jobs.items():
            try:
                results[name] = job.result()
            except Exception as exc:
                errors[name] = str(exc)
    missing_base = BASE.keys() & errors.keys()
    baseline = set().union(*(results[n] for n in BASE if n in results))
    candidates = {n: results[n] for n in CANDIDATES if n in results}
    rows = sorted(coverage(baseline, candidates), key=lambda r: (-r[3], r[0]))
    lines = ["# Native AArch64 repository coverage", "",
             f"Existing package-name union: {len(baseline)}.",
             "Counts use package names, not filenames or versions; includes architecture-independent packages.",
             "Name coverage does not establish dependency or ABI compatibility.", ""]
    if missing_base:
        lines.append("**Incomplete baseline:** " + ", ".join(sorted(missing_base)) +
                     ". Do not interpret apparent additions as verified unique coverage.")
        lines.append("")
    lines.extend(["| Repository | Total | Already available | New vs baseline | Exclusive among successful candidates |",
                  "|---|---:|---:|---:|---:|"])
    for row in rows:
        lines.append("| " + " | ".join(map(str, row)) + " |")
    if errors:
        lines.extend(["", "## Unavailable databases (not counted as zero packages)", ""])
        for name, error in errors.items():
            lines.append(f"- {name}: {error}")
    report = "\n".join(lines) + "\n"
    print(report, end="")
    if args.output:
        args.output.write_text(report, encoding="utf-8")
    return int(bool(missing_base))

if __name__ == "__main__":
    raise SystemExit(main())
