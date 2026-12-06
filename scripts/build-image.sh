#!/usr/bin/env bash
# Runs `kiwi-ng system build` and checks that the raw image and the
# reference measurements were produced.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAMPLE_DESCRIPTION="/usr/share/kiwi-image-descriptions-examples/al2023/attestable-image-example"
CUSTOM_DESCRIPTION="$ROOT/image-description"
TARGET_DIR="${TARGET_DIR:-$ROOT/image}"

SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO="sudo"

# --- pick the image description -------------------------------------------
# If the repo has its own description (a *.kiwi file or config.xml) use it,
# otherwise build the AWS sample description unchanged.
if compgen -G "$CUSTOM_DESCRIPTION/*.kiwi" >/dev/null || [ -f "$CUSTOM_DESCRIPTION/config.xml" ]; then
  DESCRIPTION="$CUSTOM_DESCRIPTION"
else
  DESCRIPTION="$SAMPLE_DESCRIPTION"
fi
echo "Using image description: $DESCRIPTION"

# --- make loop/partition devices usable inside a container -----------------
# KIWI attaches the raw image to a loop device and needs the partition nodes
# to show up under /dev. A container's /dev is a static tmpfs, so new nodes
# never appear there. Mounting the kernel's devtmpfs over /dev fixes that.
# Needs privileged mode. Skipped on a real host (EC2 instance mode).
in_container() {
  [ -f /.dockerenv ] || grep -qaE 'docker|containerd|kubepods|ecs' /proc/1/cgroup 2>/dev/null
}

if [ "${SKIP_DEV_REMOUNT:-0}" != "1" ] && in_container; then
  echo "Container detected: mounting devtmpfs on /dev"
  $SUDO mount -t devtmpfs devtmpfs /dev
  $SUDO mkdir -p /dev/pts /dev/shm
  mountpoint -q /dev/pts || $SUDO mount -t devpts devpts /dev/pts
  mountpoint -q /dev/shm || $SUDO mount -t tmpfs tmpfs /dev/shm
  [ -e /dev/fd ]     || $SUDO ln -s /proc/self/fd   /dev/fd
  [ -e /dev/stdin ]  || $SUDO ln -s /proc/self/fd/0 /dev/stdin
  [ -e /dev/stdout ] || $SUDO ln -s /proc/self/fd/1 /dev/stdout
  [ -e /dev/stderr ] || $SUDO ln -s /proc/self/fd/2 /dev/stderr
fi

if ! $SUDO losetup -f >/dev/null 2>&1; then
  echo "ERROR: no usable loop device. Enable 'Privileged' on the CodeBuild project." >&2
  exit 1
fi

# --- build ------------------------------------------------------------------
# KIWI refuses to build into a non-empty target directory.
$SUDO rm -rf "$TARGET_DIR"

$SUDO kiwi-ng \
  --loglevel 0 \
  system build \
  --description "$DESCRIPTION" \
  --target-dir "$TARGET_DIR"

# --- verify outputs -----------------------------------------------------------
mapfile -t RAW_FILES < <(find "$TARGET_DIR" -maxdepth 1 -type f -name '*.raw')
if [ "${#RAW_FILES[@]}" -ne 1 ]; then
  echo "ERROR: expected exactly one .raw file in $TARGET_DIR, found ${#RAW_FILES[@]}" >&2
  ls -la "$TARGET_DIR" >&2 || true
  exit 1
fi

PCR_FILE="$TARGET_DIR/pcr_measurements.json"
if [ ! -s "$PCR_FILE" ]; then
  echo "ERROR: $PCR_FILE was not generated." >&2
  echo "A custom image description must keep the sample's edit_boot_install.sh," >&2
  echo "which runs nitro-tpm-pcr-compute against the UKI." >&2
  exit 1
fi

# Let the non-root publish step read the outputs if kiwi ran through sudo.
$SUDO chmod a+r "${RAW_FILES[0]}" "$PCR_FILE"

echo "Raw image:    ${RAW_FILES[0]}"
echo "Measurements: $PCR_FILE"
cat "$PCR_FILE"
