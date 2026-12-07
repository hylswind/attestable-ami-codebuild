#!/usr/bin/env bash
# Gathers the build outputs into ./out for CodeBuild to upload as the build
# artifact, and writes out/exports.env for the buildspec to export.
#
# Nothing is uploaded here: the CodeBuild project's Artifacts setting does the
# upload, so the artifact checksum is computed by CodeBuild, not by this build.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_DIR="${TARGET_DIR:-$ROOT/image}"
OUT_DIR="$ROOT/out"

BUILD_ID="${CODEBUILD_BUILD_ID:-local:$(date +%Y%m%d%H%M%S)}"

RAW_FILE="$(find "$TARGET_DIR" -maxdepth 1 -type f -name '*.raw' | head -n 1)"
PCR_FILE="$TARGET_DIR/pcr_measurements.json"
[ -n "$RAW_FILE" ] || { echo "ERROR: no .raw file in $TARGET_DIR" >&2; exit 1; }
[ -s "$PCR_FILE" ] || { echo "ERROR: $PCR_FILE missing" >&2; exit 1; }

RAW_NAME="$(basename "$RAW_FILE")"
RAW_SHA256="$(sha256sum "$RAW_FILE" | cut -d' ' -f1)"
RAW_SIZE="$(stat -c %s "$RAW_FILE")"

PCR4="$(jq -r '.Measurements.PCR4 // ""' "$PCR_FILE")"
PCR7="$(jq -r '.Measurements.PCR7 // ""' "$PCR_FILE")"
PCR12="$(jq -r '.Measurements.PCR12 // ""' "$PCR_FILE")"
HASH_ALG="$(jq -r '.Measurements.HashAlgorithm // ""' "$PCR_FILE")"
[ -n "$PCR4" ] || { echo "ERROR: PCR4 not found in $PCR_FILE" >&2; exit 1; }

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

# Everything in ./out becomes the build artifact.
mv "$RAW_FILE" "$OUT_DIR/$RAW_NAME"
cp "$PCR_FILE" "$OUT_DIR/pcr_measurements.json"

# One document that ties the build, the source commit, the image and its PCRs together.
jq -n \
  --arg build_id "$BUILD_ID" \
  --arg build_arn "${CODEBUILD_BUILD_ARN:-}" \
  --arg source_version "${CODEBUILD_RESOLVED_SOURCE_VERSION:-}" \
  --arg source_repo "${CODEBUILD_SOURCE_REPO_URL:-}" \
  --arg raw_name "$RAW_NAME" \
  --arg raw_sha256 "$RAW_SHA256" \
  --argjson raw_size "$RAW_SIZE" \
  --slurpfile pcr "$PCR_FILE" \
  '{
    build: { id: $build_id, arn: $build_arn },
    source: { repo: $source_repo, resolved_version: $source_version },
    raw_image: { file: $raw_name, sha256: $raw_sha256, size_bytes: $raw_size },
    measurements: $pcr[0].Measurements
  }' > "$OUT_DIR/manifest.json"

{
  printf 'PCR4=%q\n' "$PCR4"
  printf 'PCR7=%q\n' "$PCR7"
  printf 'PCR12=%q\n' "$PCR12"
  printf 'PCR_HASH_ALGORITHM=%q\n' "$HASH_ALG"
  printf 'RAW_IMAGE_FILE=%q\n' "$RAW_NAME"
  printf 'RAW_IMAGE_SHA256=%q\n' "$RAW_SHA256"
} > "$ROOT/exports.env"

echo "Artifact contents:"
ls -la "$OUT_DIR"
cat "$OUT_DIR/manifest.json"
