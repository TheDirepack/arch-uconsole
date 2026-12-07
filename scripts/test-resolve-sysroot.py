#!/usr/bin/env python3
"""Offline unit tests for scripts/images/lib/packages/resolve-sysroot.py."""
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest

sys.dont_write_bytecode = True

RESOLVER_PATH = (
    Path(__file__).resolve().parent / "images/lib/packages/resolve-sysroot.py"
)
SPEC = importlib.util.spec_from_file_location("resolve_sysroot", RESOLVER_PATH)
resolve_sysroot = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(resolve_sysroot)


def make_pkg_bytes(name, content):
    """Build deterministic dummy archive bytes and their SHA256 digest."""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tf:
        payload = f"{name}:{content}\n".encode()
        member = tarfile.TarInfo(f"usr/share/{name}.txt")
        member.size = len(payload)
        tf.addfile(member, io.BytesIO(payload))
    data = buf.getvalue()
    return data, hashlib.sha256(data).hexdigest()


def write_repo_db(path, entries):
    """Write a synthetic Arch pacman .db tarball from (name, version, deps, provides, filename, sha256)."""
    with tarfile.open(path, "w:gz") as tf:
        for name, version, deps, provides, filename, sha256 in entries:
            desc_lines = [
                f"%FILENAME%\n{filename}",
                f"%NAME%\n{name}",
                f"%VERSION%\n{version}",
                f"%SHA256SUM%\n{sha256}",
            ]
            if deps:
                desc_lines.append("%DEPENDS%\n" + "\n".join(deps))
            if provides:
                desc_lines.append("%PROVIDES%\n" + "\n".join(provides))
            desc_bytes = ("\n\n".join(desc_lines) + "\n").encode()
            member = tarfile.TarInfo(f"{name}-{version}/desc")
            member.size = len(desc_bytes)
            tf.addfile(member, io.BytesIO(desc_bytes))


class ResolveSysrootTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.db_dir = self.root / "db"
        self.db_dir.mkdir()
        self.pkg_cache = self.root / "pkg-cache"
        self.pkg_cache.mkdir()
        self.legacy_dir = self.root / "legacy"
        self.legacy_dir.mkdir()

        self.pkg_blobs = {}
        for name in ("filesystem", "glibc", "base-lib", "app", "jack2", "pipewire-jack", "intltool"):
            filename = f"{name}-1.0-1-aarch64.pkg.tar.gz"
            blob, digest = make_pkg_bytes(name, "v1")
            self.pkg_blobs[name] = (filename, digest, blob)
            (self.legacy_dir / filename).write_bytes(blob)

        write_repo_db(
            self.db_dir / "core.db",
            [
                ("filesystem", "1.0-1", [], [], self.pkg_blobs["filesystem"][0], self.pkg_blobs["filesystem"][1]),
                ("glibc", "1.0-1", ["filesystem"], [], self.pkg_blobs["glibc"][0], self.pkg_blobs["glibc"][1]),
                ("base-lib", "1.0-1", ["glibc>=2.38"], [], self.pkg_blobs["base-lib"][0], self.pkg_blobs["base-lib"][1]),
            ],
        )
        write_repo_db(
            self.db_dir / "extra.db",
            [
                ("app", "1.0-1", ["base-lib", "jack=2"], [], self.pkg_blobs["app"][0], self.pkg_blobs["app"][1]),
                ("jack2", "1.0-1", ["glibc"], ["jack=2"], self.pkg_blobs["jack2"][0], self.pkg_blobs["jack2"][1]),
                ("pipewire-jack", "1.0-1", ["glibc"], ["jack=2"], self.pkg_blobs["pipewire-jack"][0], self.pkg_blobs["pipewire-jack"][1]),
                ("intltool", "1.0-1", [], [], self.pkg_blobs["intltool"][0], self.pkg_blobs["intltool"][1]),
                # Duplicate name already defined in core must not overwrite core entry.
                ("glibc", "9.9-9", [], [], "bad-glibc.pkg.tar.gz", "0" * 64),
            ],
        )

    def test_load_and_resolve_closure_preferred_provider(self):
        dbs = resolve_sysroot.load_databases(self.db_dir)
        self.assertEqual(dbs["glibc"]["repo"], "core")
        order = resolve_sysroot.resolve_closure(
            dbs,
            ["filesystem", "glibc", "app", "intltool"],
            {"jack": "pipewire-jack"},
        )
        self.assertEqual(
            order,
            ["filesystem", "glibc", "app", "intltool", "base-lib", "pipewire-jack"],
        )
        self.assertNotIn("jack2", order)

    def test_incremental_leaf_update_and_wipe_triggers(self):
        dbs = resolve_sysroot.load_databases(self.db_dir)
        order = resolve_sysroot.resolve_closure(
            dbs, ["filesystem", "glibc", "app", "intltool"], {"jack": "pipewire-jack"}
        )
        current_map = {p: (dbs[p]["filename"], dbs[p]["sha256"]) for p in order}

        # Changing only a leaf package updates incrementally without wiping.
        stale_leaf = dict(current_map)
        stale_leaf["app"] = ("app-0.9-1-aarch64.pkg.tar.gz", "a" * 64)
        _, wipe, to_extract = resolve_sysroot.plan_extraction(
            dbs, order, stale_leaf, True, False, True
        )
        self.assertFalse(wipe)
        self.assertEqual(to_extract, ["app"])

        # Missing intltool extracts intltool only without wiping sysroot.
        _, wipe, to_extract = resolve_sysroot.plan_extraction(
            dbs, order, current_map, True, False, False
        )
        self.assertFalse(wipe)
        self.assertEqual(to_extract, ["intltool"])

        # Changing glibc, filesystem, invalid manifest, or force_wipe forces a full wipe with filesystem first.
        for label, old_map, manifest_valid, force_wipe in [
            ("glibc-changed", {**current_map, "glibc": ("old", "0" * 64)}, True, False),
            ("filesystem-changed", {**current_map, "filesystem": ("old", "0" * 64)}, True, False),
            ("invalid-manifest", {}, False, False),
            ("force-wipe", current_map, True, True),
        ]:
            with self.subTest(label=label):
                _, wipe, to_extract = resolve_sysroot.plan_extraction(
                    dbs, order, old_map, manifest_valid, force_wipe, True
                )
                self.assertTrue(wipe)
                self.assertEqual(to_extract[0], "filesystem")
                self.assertEqual(set(to_extract), set(order))

    def test_seed_legacy_cache_skips_part_and_preserves_source(self):
        part = self.legacy_dir / "ignored.pkg.tar.zst.part.999"
        part.write_bytes(b"partial")
        subdir = self.legacy_dir / "nested"
        subdir.mkdir()

        resolve_sysroot.seed_legacy_cache(self.legacy_dir, self.pkg_cache)
        self.assertTrue((self.pkg_cache / self.pkg_blobs["app"][0]).is_file())
        self.assertTrue((self.legacy_dir / self.pkg_blobs["app"][0]).is_file())
        self.assertFalse((self.pkg_cache / part.name).exists())
        self.assertFalse((self.pkg_cache / subdir.name).exists())

    def test_main_end_to_end_cached_and_incremental(self):
        manifest_path = self.root / "sysroot.manifest.tsv"
        plan_path = self.root / "plan.txt"
        manifest_out = self.root / "manifest.new"
        wipe_out = self.root / "wipe.flag"
        spec = json.dumps({
            "preferred": {"jack": "pipewire-jack"},
            "roots": ["filesystem", "glibc", "app", "intltool"],
        })

        # Initial resolution with empty manifest: wipe=1, seeded cache requires zero network.
        resolve_sysroot.main([
            str(self.db_dir),
            str(self.pkg_cache),
            str(self.legacy_dir),
            str(manifest_path),
            "0",
            "0",
            str(plan_path),
            str(manifest_out),
            str(wipe_out),
            spec,
        ])
        self.assertEqual(wipe_out.read_text().strip(), "1")
        planned = [line.split("\t")[0] for line in plan_path.read_text().splitlines() if line]
        self.assertEqual(planned[0], "filesystem")
        self.assertEqual(set(planned), {"filesystem", "glibc", "app", "intltool", "base-lib", "pipewire-jack"})

        # Persist manifest and re-run with intltool present: no wipe, nothing to extract.
        manifest_path.write_text(manifest_out.read_text())
        resolve_sysroot.main([
            str(self.db_dir),
            str(self.pkg_cache),
            str(self.legacy_dir),
            str(manifest_path),
            "0",
            "1",
            str(plan_path),
            str(manifest_out),
            str(wipe_out),
            spec,
        ])
        self.assertEqual(wipe_out.read_text().strip(), "0")
        self.assertEqual(plan_path.read_text().strip(), "")


if __name__ == "__main__":
    unittest.main()
