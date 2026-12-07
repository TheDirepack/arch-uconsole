.DEFAULT_GOAL := help

MODULE ?= cm4
BUILD_DIR ?= .image-build
IMAGE_DIR ?= images
IMAGE_SIZE ?= 28G
BUILD_FLAGS ?=
PROFILES ?=
PKG ?=

BUILD_ENV := UCONSOLE_MODULE="$(MODULE)" UCONSOLE_BUILD_DIR="$(BUILD_DIR)" UCONSOLE_IMAGE_DIR="$(IMAGE_DIR)" UCONSOLE_IMAGE_SIZE="$(IMAGE_SIZE)"
HOST_PKG_TARGETS := yaml-cpp08-compat meshtasticd-bin libglycin-warmup direwolf gpredict sdrpp-git mepo

.PHONY: help all core niri-dux plasma-bigscreen desktops dry-run stage \
	sync-dbs host-packages rebuild-pkg host-wheels \
	lint-shell lint-python lint-desktop lint-pkgbuilds test check

help:
	@printf '%s\n' \
		'Usage: make <target> [VAR=value ...]' \
		'' \
		'Image targets:' \
		'  all               Build all profiles (core, plasma-bigscreen, niri-dux)' \
		'  core              Build the Core console image' \
		'  niri-dux          Build the Niri + Dux desktop image' \
		'  plasma-bigscreen  Build the KDE Plasma Bigscreen image' \
		'  desktops          Build both desktops concurrently reusing Core (--reuse-core --parallel)' \
		'  dry-run           Print resolved checkpoint and VM build plan without modifying artifacts' \
		'  stage             Run host-only staging and e2fsck verification (--host-only)' \
		'' \
		'Host staging / package targets:' \
		'  sync-dbs          Sync Arch Linux ARM and supplemental pacman databases' \
		'  host-packages     Build and verify host cross-compiled ARM64 packages' \
		'  rebuild-pkg       Invalidate stamp for PKG=<name> and rebuild via host-packages' \
		'                    Valid PKG values: $(HOST_PKG_TARGETS)' \
		'  host-wheels       Build and stage ARM64 Python wheelhouse + CHIRP assets' \
		'' \
		'Validation targets:' \
		'  check             Run lint-shell, lint-python, lint-desktop, and test' \
		'  lint-shell        Run sh/bash syntax checks and ShellCheck on tracked scripts' \
		'  lint-python       Byte-compile Python tools and tests under scripts/' \
		'  lint-desktop      Validate desktop entries under config/ and scripts/images/' \
		'  lint-pkgbuilds    Run namcap on custom PKGBUILDs (requires Arch namcap)' \
		'  test              Run all offline shell and Python regression suites' \
		'' \
		'Variables (current defaults):' \
		'  MODULE=$(MODULE)  BUILD_DIR=$(BUILD_DIR)  IMAGE_DIR=$(IMAGE_DIR)  IMAGE_SIZE=$(IMAGE_SIZE)' \
		'  BUILD_FLAGS=$(BUILD_FLAGS)  PROFILES=$(PROFILES)  PKG=$(PKG)'

all:
	$(BUILD_ENV) bash scripts/build-desktop-images.sh $(BUILD_FLAGS) $(PROFILES)

core niri-dux plasma-bigscreen:
	$(BUILD_ENV) bash scripts/build-desktop-images.sh $(BUILD_FLAGS) $@

desktops:
	$(BUILD_ENV) bash scripts/build-desktop-images.sh --reuse-core --parallel $(BUILD_FLAGS) plasma-bigscreen niri-dux

dry-run:
	$(BUILD_ENV) bash scripts/build-desktop-images.sh --dry-run $(BUILD_FLAGS) $(PROFILES)

stage:
	$(BUILD_ENV) bash scripts/build-desktop-images.sh --host-only $(BUILD_FLAGS) $(PROFILES)

sync-dbs:
	bash scripts/images/host-prefetch-packages "$(CURDIR)" "$(BUILD_DIR)" sync-only "$(BUILD_DIR)/sync-stage"

host-packages:
	bash scripts/images/host-build-packages "$(CURDIR)" "$(BUILD_DIR)" "$(BUILD_DIR)/host-packages"

rebuild-pkg:
	@case "$(PKG)" in \
		yaml-cpp08-compat|meshtasticd-bin|libglycin-warmup|direwolf|gpredict|sdrpp-git|mepo) ;; \
		*) \
			printf 'Invalid or missing PKG="%s". Valid targets: %s\n' "$(PKG)" "$(HOST_PKG_TARGETS)" >&2; \
			exit 2 ;; \
	esac
	rm -f -- "$(BUILD_DIR)/host-packages/.$(PKG).key"
	bash scripts/images/host-build-packages "$(CURDIR)" "$(BUILD_DIR)" "$(BUILD_DIR)/host-packages"

host-wheels:
	bash scripts/images/host-build-wheels "$(CURDIR)" "$(BUILD_DIR)" "$(BUILD_DIR)/wheel-stage"

lint-shell:
	bash scripts/validate-shell.sh

lint-python:
	@tmp=$$(mktemp -d); \
	trap 'rm -rf -- "$$tmp"' EXIT; \
	export PYTHONPYCACHEPREFIX="$$tmp"; \
	find scripts -type f ! -path '*/__pycache__/*' ! -name '*.pyc' | LC_ALL=C sort | while IFS= read -r path; do \
		case "$$path:$$(head -n 1 "$$path" 2>/dev/null)" in \
			*.py:*|*python*) \
				printf 'Checking %s (python3)\n' "$$path"; \
				python3 -m py_compile "$$path" || exit 1 ;; \
		esac; \
	done

lint-desktop:
	find config -name '*.desktop' -print0 | xargs -0 -r -n1 desktop-file-validate
	desktop-file-validate scripts/images/rotate-panel.desktop

lint-pkgbuilds:
	@command -v namcap >/dev/null 2>&1 || { echo 'Missing prerequisite: namcap (run on Arch Linux or via CI)' >&2; exit 1; }
	find scripts/sdr/pkgs -name PKGBUILD -print0 | xargs -0 -r bash scripts/lint-packages.sh

test:
	@set -e; \
	export PYTHONDONTWRITEBYTECODE=1; \
	for t in scripts/test-*.sh; do \
		printf '==> %s\n' "$$t"; \
		bash "$$t"; \
	done; \
	for t in scripts/test-*.py; do \
		printf '==> %s\n' "$$t"; \
		python3 "$$t"; \
	done

check: lint-shell lint-python lint-desktop test
