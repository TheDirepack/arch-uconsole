"""Resolve Arch Linux ARM sysroot dependencies and sync needed package archives."""
import concurrent.futures
import errno
import hashlib
import json
import os
import re
import shutil
import sys
import tarfile
import threading
import time
import urllib.request


def parse_sections(text):
    """Parse an Arch pacman sync DB desc/depends entry into section lists."""
    sections = {}
    cur = None
    for line in text.splitlines():
        if line.startswith('%') and line.endswith('%'):
            cur = line[1:-1]
            sections[cur] = []
        elif cur and line != '':
            sections[cur].append(line)
    return sections


def load_databases(db_dir, repos=('core', 'extra')):
    """Load package metadata dictionaries from pacman .db tarballs."""
    dbs = {}
    for repo in repos:
        path = os.path.join(db_dir, f'{repo}.db')
        with tarfile.open(path, 'r:*') as tf:
            temp = {}
            for m in tf.getmembers():
                if not m.isfile():
                    continue
                pkgdir, fname = m.name.split('/', 1)
                if fname in ('desc', 'depends'):
                    s = parse_sections(tf.extractfile(m).read().decode('utf-8', 'replace'))
                    temp.setdefault(pkgdir, {}).update(s)
            for s in temp.values():
                name = s['NAME'][0]
                if name in dbs:
                    continue
                dbs[name] = {
                    'repo': repo,
                    'filename': s['FILENAME'][0],
                    'sha256': s.get('SHA256SUM', [''])[0],
                    'depends': [re.split(r'[<>=]', x)[0] for x in s.get('DEPENDS', [])],
                    'provides': [re.split(r'[<>=]', x)[0] for x in s.get('PROVIDES', [])],
                }
    return dbs


def resolve_closure(dbs, roots, preferred):
    """Compute transitive dependency closure honoring preferred virtual providers."""
    provides = {}
    for name, d in dbs.items():
        provides.setdefault(name, []).append(name)
        for p in d['provides']:
            provides.setdefault(p, []).append(name)

    seen = set()
    order = []
    stack = list(roots)
    while stack:
        req = stack.pop(0)
        pkg = preferred.get(req, req)
        if pkg not in dbs and req in provides:
            cands = sorted(provides[req])
            pkg = next((c for c in cands if c in preferred.values()), cands[0])
        if pkg not in dbs or pkg in seen:
            continue
        seen.add(pkg)
        order.append(pkg)
        for dep in dbs[pkg]['depends']:
            if dep not in seen:
                stack.append(dep)
    return order


def read_manifest(path):
    """Read an existing sysroot manifest TSV into (mapping, valid_flag)."""
    old_map = {}
    manifest_valid = False
    if os.path.isfile(path) and os.path.getsize(path) > 0:
        manifest_valid = True
        with open(path, 'r', encoding='utf-8') as f:
            for raw in f:
                line = raw.rstrip('\n')
                if not line:
                    continue
                parts = line.split('\t')
                if len(parts) != 3:
                    manifest_valid = False
                    old_map.clear()
                    break
                old_map[parts[0]] = (parts[1], parts[2])
        if not old_map:
            manifest_valid = False
    return old_map, manifest_valid


def plan_extraction(dbs, order, old_map, manifest_valid, force_wipe, intltool_present):
    """Determine whether the sysroot must be wiped and which packages to extract."""
    new_map = {p: (dbs[p]['filename'], dbs[p]['sha256']) for p in order}
    wipe = (
        force_wipe
        or (not manifest_valid)
        or any(old_map.get(k) != new_map.get(k) for k in ('filesystem', 'glibc'))
    )

    if wipe:
        to_extract = list(order)
    else:
        to_extract = [p for p in order if old_map.get(p) != new_map[p]]
        if (not intltool_present) and 'intltool' in dbs and 'intltool' not in to_extract:
            to_extract.append('intltool')

    # Extract filesystem first so root symlinks (/lib -> usr/lib, etc.) exist beforehand.
    to_extract.sort(key=lambda p: (0 if p == 'filesystem' else 1, p))
    return new_map, wipe, to_extract


def seed_legacy_cache(legacy_pkg_dir, pkg_cache):
    """Hardlink or copy existing archives from legacy_pkg_dir into pkg_cache."""
    if not os.path.isdir(legacy_pkg_dir):
        return
    with os.scandir(legacy_pkg_dir) as it:
        for entry in it:
            if '.part' in entry.name or not entry.is_file(follow_symlinks=False):
                continue
            dst = os.path.join(pkg_cache, entry.name)
            if os.path.exists(dst):
                continue
            try:
                os.link(entry.path, dst)
            except FileExistsError:
                pass
            except OSError as exc:
                if exc.errno != errno.EXDEV:
                    raise
                tmp_seed = f'{dst}.part.{os.getpid()}.{threading.get_ident()}'
                try:
                    shutil.copyfile(entry.path, tmp_seed)
                    os.replace(tmp_seed, dst)
                finally:
                    if os.path.exists(tmp_seed):
                        try:
                            os.unlink(tmp_seed)
                        except OSError:
                            pass


def file_sha256(path):
    """Compute hex SHA256 digest for path."""
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def ensure_package(pkg, dbs, pkg_cache, mirrors):
    """Download and verify pkg archive into pkg_cache if absent or digest mismatches."""
    info = dbs[pkg]
    repo = info['repo']
    filename = info['filename']
    expected = info['sha256']
    dest = os.path.join(pkg_cache, filename)

    if os.path.isfile(dest) and os.path.getsize(dest) > 0:
        if not expected or file_sha256(dest) == expected:
            return

    last_err = None
    for round_idx in range(2):
        if round_idx > 0:
            time.sleep(2)
        for mirror in mirrors:
            url = f'{mirror}/{repo}/{filename}'
            tmp = f'{dest}.part.{os.getpid()}.{threading.get_ident()}'
            try:
                req = urllib.request.Request(
                    url, headers={'User-Agent': 'uconsole-host-build/1.0'}
                )
                h = hashlib.sha256()
                with urllib.request.urlopen(req, timeout=30) as resp, open(tmp, 'wb') as out_f:
                    while True:
                        chunk = resp.read(65536)
                        if not chunk:
                            break
                        h.update(chunk)
                        out_f.write(chunk)
                if os.path.getsize(tmp) == 0:
                    raise ValueError(f'Empty download for {filename}')
                if expected and h.hexdigest() != expected:
                    raise ValueError(
                        f'SHA256 mismatch for {filename}: got {h.hexdigest()}, expected {expected}'
                    )
                os.replace(tmp, dest)
                return
            except Exception as exc:
                last_err = exc
                if os.path.exists(tmp):
                    try:
                        os.unlink(tmp)
                    except OSError:
                        pass
    raise RuntimeError(f'Failed to download {filename}: {last_err}')


def main(argv=None):
    """CLI entry point invoked by setup_sysroot in sysroot.sh."""
    args = sys.argv[1:] if argv is None else list(argv)
    (
        db_dir,
        pkg_cache,
        legacy_pkg_dir,
        sysroot_manifest,
        force_wipe_str,
        intltool_present_str,
        plan_out,
        manifest_out,
        wipe_out,
        spec_json,
        *mirrors,
    ) = args

    force_wipe = force_wipe_str == '1'
    intltool_present = intltool_present_str == '1'
    spec = json.loads(spec_json)
    preferred = spec['preferred']
    roots = spec['roots']

    dbs = load_databases(db_dir)
    order = resolve_closure(dbs, roots, preferred)
    old_map, manifest_valid = read_manifest(sysroot_manifest)
    new_map, wipe, to_extract = plan_extraction(
        dbs, order, old_map, manifest_valid, force_wipe, intltool_present
    )

    seed_legacy_cache(legacy_pkg_dir, pkg_cache)

    if to_extract:
        with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
            futures = [pool.submit(ensure_package, p, dbs, pkg_cache, mirrors) for p in to_extract]
            for fut in futures:
                fut.result()

    with open(manifest_out, 'w', encoding='utf-8') as f:
        for p in sorted(order):
            fn, sha = new_map[p]
            f.write(f'{p}\t{fn}\t{sha}\n')

    with open(plan_out, 'w', encoding='utf-8') as f:
        for p in to_extract:
            f.write(f"{p}\t{dbs[p]['filename']}\n")

    with open(wipe_out, 'w', encoding='utf-8') as f:
        f.write('1\n' if wipe else '0\n')

    print(f'Resolved {len(order)} sysroot packages (wipe={int(wipe)}, extract={len(to_extract)})')


if __name__ == '__main__':
    main()
