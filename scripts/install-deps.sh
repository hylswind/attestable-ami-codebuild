#!/usr/bin/env bash
# Installs KIWI NG, the NitroTPM tools and the AWS sample image description.
set -euo pipefail

SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO="sudo"

# The attestable-image tooling is only packaged for Amazon Linux 2023.
. /etc/os-release
if [ "${ID:-}" != "amzn" ] || [ "${VERSION_ID:-}" != "2023" ]; then
  echo "ERROR: this build needs Amazon Linux 2023, found: ${PRETTY_NAME:-unknown}" >&2
  echo "Use the CodeBuild image aws/codebuild/amazonlinux-x86_64-standard:5.0 (or the aarch64 one)." >&2
  exit 1
fi

$SUDO dnf install -y \
  kiwi-cli \
  python3-kiwi \
  kiwi-systemdeps-core \
  python3-poetry-core \
  qemu-img \
  veritysetup \
  erofs-utils \
  aws-nitro-tpm-tools \
  kiwi-image-descriptions-examples \
  jq

kiwi-ng --version
