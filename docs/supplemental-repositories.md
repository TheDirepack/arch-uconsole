# Supplemental native pacman repositories

This is a repository-level coverage review, not an individual package certification scheme. Keep Arch Linux ARM and uconsole-arch ahead of supplemental repositories, and use normal pacman installs and upgrades. SteamOS remains available by default. Do not introduce another package manager or convert packages.

## Coverage and selection

The [coverage workflow](../.github/workflows/repository-coverage.yml) downloads only the current repository DBs, compares distinct aarch64/any package names with ALARM core/extra/alarm/aur, uconsole-arch and the pinned SteamOS core/extra snapshot, and reports overlap, added names and names unique among candidate sources. It does not download, execute or individually test packages. Unavailable DBs are reported separately, not counted as empty. A name difference is evidence of potential coverage, not proof of ABI compatibility.

| Source | Assessment and decision |
|---|---|
| [Arch Linux CN](https://github.com/archlinuxcn/repo) | Broad AUR-derived application coverage. Native ARM64 mirror exists; prioritize. |
| [BlackArch](https://www.blackarch.org/downloads.html) | Distinct security-tool collection, current signed ARM64 index. Offer as optional native repo. Do not install the entire collection. |
| [arch4edu](https://github.com/arch4edu/arch4edu) | Live signed ARM64 package index, focused engineering/science/development packages rather than a second distribution. Consider alongside CN after measured overlap. |
| [7Ji](https://github.com/7Ji/archrepo) | ALARM-specific media and SBC repository; useful optional multimedia coverage, but significant board-specific content and possible duplicate video-stack packages. |
| [arch.bens.haus](https://ports.archlinux.page/aarch64/) | Broad alternative Arch port for ARMv8; likely substantial core/extra overlap, not a supplemental app repository by design. Compare DBs before adding. Distinct repository names would be needed to coexist with ALARM. |
| [Martchus](https://github.com/Martchus/PKGBUILDs), [nikarh](https://github.com/nikarh/arch-repo) | Smaller personal package collections; compare their marginal coverage first. |
| [Sl's repository](https://arch.slsrepo.com/) | Advertises SigLevel = Never; not enabled. Audit coverage only. |
| [Arch Sink](https://github.com/archsink), [1usOS](https://github.com/1usOS/PKGBUILDs) | No verified reachable ARM64 DB endpoint in this review. Revisit only if a maintained native DB is found. |
| Manjaro ARM | Separate distribution with different release cadence. Defer rather than mix another complete base system. |

No exact overlap numbers are asserted until the coverage workflow completes.

## Native installation

The core image overlay contains standard pacman configuration fragments in
`/etc/pacman.d/uconsole-repos/`; the same fragments can be copied from
`config/image/core/etc/pacman.d/uconsole-repos/` on a manual install.
They are intentionally not included automatically until repository-level coverage
and trust bootstrap have been checked. There is no special resolver, whitelist,
or package selection layer for end-user installs.

Before adding a repository, initialize its signing keys using the upstream
instructions linked above (BlackArch provides a verified bootstrap script;
Arch Linux CN and arch4edu provide keyrings; 7Ji documents direct trust).
Verify the signing-key fingerprint from upstream; do not use SigLevel = Never
or TrustAll to work around missing keys. If upstream already added the same
repository, do not add a duplicate section.

Add an Include line for the selected fragment at the bottom of /etc/pacman.conf,
for example:

```ini
Include = /etc/pacman.d/uconsole-repos/archlinuxcn.conf
```

Then refresh/upgrade normally with sudo pacman -Syu. Normal repository ordering
applies. Inspect transactions that replace base libraries or CM4-specific
kernel/firmware packages. Remove the Include line to disable a source; packages
already installed from that source remain installed. This does not guarantee
that every binary from an independently maintained repository works on CM4.

## Build integration

Existing host prefetch uses the ALARM/uConsole DBs and currently stages SteamOS
separately. PR #17 is validating the release pipeline. Keep the current image
package selection unchanged until that build succeeds; extend its frozen DB
and download paths once the chosen sources are known. Do not introduce a second
package resolver or per-package manual approval process. The fragments above
are staged but not enabled and are not a completed build-time integration.
