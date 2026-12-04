#!/usr/bin/env python3
import importlib.util
import io
from pathlib import Path
import tarfile
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("audit", Path(__file__).with_name("audit-package-repos.py"))
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)

class CoverageTest(unittest.TestCase):
    def test_package_names(self):
        with tempfile.TemporaryDirectory() as directory:
            db = Path(directory) / "test.db"
            with tarfile.open(db, "w:gz") as archive:
                for name, version, arch in [("a", "1", "aarch64"), ("a", "2", "aarch64"),
                                            ("b", "1", "any"), ("c", "1", "x86_64")]:
                    data = f"%NAME%\n{name}\n\n%ARCH%\n{arch}\n\n".encode()
                    member = tarfile.TarInfo(f"{name}-{version}/desc")
                    member.size = len(data)
                    archive.addfile(member, io.BytesIO(data))
            self.assertEqual(audit.read_names(db), {"a", "b"})

    def test_coverage(self):
        rows = list(audit.coverage({"a", "b"}, {"one": {"a", "c", "d"}, "two": {"b", "d", "e"}}))
        self.assertEqual(rows, [("one", 3, 1, 2, 1), ("two", 3, 1, 2, 1)])

if __name__ == "__main__":
    unittest.main()
