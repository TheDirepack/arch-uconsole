#!/usr/bin/env python3
"""Test the actual boot configuration helper on disposable fixtures."""
import importlib.machinery
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/images/configure-aio-boot"
loader = importlib.machinery.SourceFileLoader("boot", str(SCRIPT))
spec = importlib.util.spec_from_loader(loader.name, loader)
boot = importlib.util.module_from_spec(spec)
loader.exec_module(boot)


class BootProfiles(unittest.TestCase):
    def test_normalization(self):
        reference = (ROOT / "config/config.txt.reference").read_text()
        for module, other in (("cm4", "cm5"), ("cm5", "cm4")):
            updated = boot.configure(reference, module)
            self.assertEqual(updated, boot.configure(updated, module))
            self.assertIn(f"kernel=vmlinuz-linux-uconsole-{module}-git", updated)
            self.assertIn(f"kernel=vmlinuz-linux-uconsole-{other}-git", updated)
            for setting in boot.SETTINGS[module]:
                block = updated.split(f"[{module}]", 1)[1].split("[", 1)[0]
                self.assertEqual(block.splitlines().count(setting), 1)
        broken = reference.replace("[cm5]", "[pi5]")
        with self.assertRaises(ValueError):
            boot.configure(broken, "cm5")
        duplicate = reference.replace("kernel=vmlinuz-linux-uconsole-cm5-git",
                                      "kernel=vmlinuz-linux-uconsole-cm5-git\nkernel=wrong")
        with self.assertRaises(ValueError):
            boot.configure(duplicate, "cm5")

    def test_cmdline_and_files(self):
        reference = (ROOT / "config/config.txt.reference").read_text()
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "config.txt").write_text(reference)
            (root / "cmdline.txt").write_text("root=LABEL=alarm-root console=serial0,115200 console=tty1 rw\n")
            for args, success in ((["cm4", folder], True),
                                  (["cm4", folder, "--check"], True),
                                  (["cm4", folder, "--check", "--verify-files"], False)):
                result = subprocess.run([sys.executable, str(SCRIPT), *args], capture_output=True)
                self.assertEqual(result.returncode == 0, success, result.stderr)
            self.assertEqual((root / "cmdline.txt").read_text(),
                             "root=LABEL=alarm-root console=tty1 rw\n")

    def test_module_specific_artifacts(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "overlays").mkdir()
            for name in ("overlays/dwc2.dtbo", "overlays/i2c-rtc.dtbo", "overlays/spi1-1cs.dtbo"):
                (root / name).write_bytes(b"fixture")
            for module, artifacts in (
                ("cm4", ("start4.elf", "fixup4.dat", "bootcode.bin", "bcm2711-rpi-cm4.dtb",
                         "overlays/vc4-kms-v3d-pi4.dtbo", "overlays/audremap.dtbo")),
                ("cm5", ("bcm2712-rpi-cm5-cm5io.dtb",
                         "overlays/vc4-kms-v3d-pi5.dtbo", "overlays/audremap-pi5.dtbo")),
            ):
                names = (*artifacts, f"vmlinuz-linux-uconsole-{module}-git",
                         f"initramfs-linux-uconsole-{module}-git.img",
                         f"overlays/clockworkpi-uconsole-{module}.dtbo")
                with self.assertRaises(ValueError):
                    boot.check_files(root, module)
                for name in names:
                    (root / name).write_bytes(b"fixture")
                boot.check_files(root, module)
                (root / names[-1]).unlink()
                with self.assertRaises(ValueError):
                    boot.check_files(root, module)

    def test_external_rtc_selection_and_diagnostics(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            internal = root / "class/rtc/rtc0"
            internal.mkdir(parents=True)
            (internal / "name").write_text("rp1-rtc")
            external = root / "class/rtc/rtc2"
            external.mkdir()
            (external / "name").write_text("rtc-pcf85063")
            bin_dir = root / "bin"
            bin_dir.mkdir()
            for name, contents in (
                ("hwclock", '#!/bin/sh\nprintf "%s\\n" "$@"\nexit "${MOCK_RTC_STATUS:-0}"\n'),
                ("sleep", "#!/bin/sh\nexit 0\n"),
            ):
                command = bin_dir / name
                command.write_text(contents)
                command.chmod(0o755)
            env = dict(os.environ, AIO_RTC_SYSFS=folder,
                       PATH=str(bin_dir) + ":" + os.environ["PATH"])
            script = ROOT / "config/aio-v2/aio-rtc-fix"
            result = subprocess.run(["sh", str(script)], env=env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0)
            self.assertIn("--rtc=/dev/rtc2", result.stdout)
            self.assertNotIn("rtc0", result.stdout)
            result = subprocess.run(["sh", str(script)], env=dict(env, MOCK_RTC_STATUS="1"),
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 0)
            self.assertIn("clock synchronization failed", result.stderr)
            (external / "name").unlink()
            result = subprocess.run(["sh", str(script)], env=env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0)
            self.assertIn("RTC unavailable", result.stderr)
            self.assertEqual(result.stdout, "")

    def test_cm5_repair_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "config.txt").touch()
            for args in (["--module", "cm5", folder], [folder]):
                result = subprocess.run(["bash", str(ROOT / "scripts/fix-boot-firmware.sh"), *args], capture_output=True)
                self.assertNotEqual(result.returncode, 0)

if __name__ == "__main__":
    unittest.main()
