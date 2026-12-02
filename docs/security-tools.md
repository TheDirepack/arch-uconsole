# Security tooling

A lean 56-package security toolkit for a uConsole cyberdeck. Every package
comes from the official Arch Linux ARM repositories — not a 2,500-package Kali
metapackage.

> [!NOTE]
> These tools are optional and **not** preinstalled on the CM4 Core or desktop
> images (except `bind` and `7zip`, which are in `common-packages.txt`). You can
> run [`scripts/install-sec-tools.sh`](../scripts/install-sec-tools.sh) on
> either a prebuilt CM4 image or a manual install.

## Installation

```bash
./scripts/install-sec-tools.sh
```

This installs everything in [`scripts/security-packages.txt`](../scripts/security-packages.txt)
(waiting for any active `pacman` run, logging to `/tmp/sectools.log`) and creates
`/usr/local/bin/exiftool`.

Or install manually with `pacman`:

```bash
sudo pacman -S --needed $(tr '\n' ' ' < scripts/security-packages.txt)
```

---

## What is included

| Area | Packages |
| --- | --- |
| Scanning | `nmap`, `rustscan`, `masscan`, `arp-scan`, `fping`, `whois` |
| Traffic | `tcpdump`, `wireshark-cli` (`tshark`), `termshark`, `mitmproxy`, `sslscan`, `socat` |
| Wireless | `aircrack-ng`, `hcxtools`, `hcxdumptool`, `wifite`, `reaver`, `bully`, `pixiewps`, `cowpatty`, `mdk4`, `wavemon`, `macchanger`, `iw` |
| Web | `nikto`, `sqlmap`, `gobuster` |
| Credentials | `hydra`, `hashcat` |
| Reversing | `radare2`, `binwalk`, `checksec`, `patchelf`, `hexedit`, `strace`, `ltrace` |
| Forensics | `foremost`, `testdisk`, `sleuthkit`, `yara`, `perl-image-exiftool`, `squashfs-tools`, `7zip`, `cabextract` |
| Privacy | `tor`, `torsocks`, `proxychains-ng`, `openvpn`, `wireguard-tools` |
| Exploits | `exploitdb` (`searchsploit`) |
| Network basics | `bind` (`dig`), `traceroute`, `mtr`, `openbsd-netcat`, `ipcalc`, `rlwrap` |

---

## Notes

- **`exiftool` PATH:** Arch installs `exiftool` under `/usr/bin/vendor_perl/exiftool`.
  If you install manually without `install-sec-tools.sh`, symlink it onto your
  `PATH`:

  ```bash
  sudo ln -sf /usr/bin/vendor_perl/exiftool /usr/local/bin/exiftool
  ```

- **Not in official ALARM repos:** `ffuf`, `dirb`, `john`, and `seclists` have
  no official Arch Linux ARM package; build them from the AUR if needed.
- **Pairs with AIO V2:** Combine with the radio/GPS tools in [AIO V2](aio-v2.md)
  and [SDR toolkit](sdr-toolkit.md) for RF/wireless workflows.
- **`hashcat` on CM4:** The VideoCore GPU has no usable OpenCL support, so
  `hashcat` runs CPU-only across four Cortex-A72 cores. Use it for light tests
  and learning, not throughput cracking.
