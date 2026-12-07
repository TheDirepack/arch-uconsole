# Contributing

This project builds Arch Linux ARM images for the ClockworkPi uConsole. The current documented hardware baseline is CM4; report CM5 support separately rather than assuming compatibility.

## Before submitting

- Search existing issues and PRs. Keep changes focused and describe the problem, affected image profiles and proposed fix.
- Read [image builder documentation](docs/desktop-images.md), [manual installation](docs/manual-install.md) and the relevant hardware/tool documentation.
- Preserve existing entry points, upstream credits, copyright notices and package licenses. The README declares MIT for this repository; third-party recipes, patches, firmware and distributed packages retain their own terms. Flag unclear provenance for maintainer review.

## Build and validate

From a Linux build host, follow the prerequisites in [desktop-images.md](docs/desktop-images.md#host-prerequisites).

```sh
./scripts/build-desktop-images.sh core
./scripts/build-desktop-images.sh niri-dux
./scripts/build-desktop-images.sh plasma-bigscreen
make check
```

Build the affected profiles; a full build is unnecessary for documentation-only changes. Run `make check` for offline static/regression validation, or check shell scripts with their declared interpreter's syntax checker and ShellCheck, custom PKGBUILDs with namcap on Arch, and desktop/systemd/Niri configuration with the relevant native validators. Do not execute image provisioning scripts directly on your host to test syntax. Report checks you actually ran and any failures or untested paths.

For package changes, preserve architecture support, pin sources and verify checksums where available. Explain cache invalidation when changing build inputs. For hardware changes, document the module, expansion board, kernel, image profile, expected rail states and actual test results. Avoid destructive flashing or changing GPIO/RTC state without verifying the target.

## Reporting problems

Include the image profile and build commit, CM4/CM5 model, expansion board, relevant package/kernel versions, reproduction steps, expected and actual behavior, and useful logs. Remove passwords, tokens and personal data. For a failed build, include the failing stage and first relevant error, not just the final exit code.
