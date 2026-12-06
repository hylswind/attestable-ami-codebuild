#!/usr/bin/env bash
# Uploads the raw image, the reference measurements and a manifest to S3,
# and writes out/exports.env for the buildspec to export.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_DIR="${TARGET_DIR:-$ROOT/image}"
OUT_DIR="$ROOT/out"

: "${ARTIFACT_BUCKET:?Set the ARTIFACT_BUCKET environment variable on the CodeBuild project}"
PREFIX="${ARTIFACT_PREFIX:-builds}"

# CODEBUILD_BUILD_ID looks like "<project>:<uuid>"; use it as "<project>/<uuid>".
BUILD_ID="${CODEBUILD_BUILD_ID:-local:$(date +%Y%m%d%H%M%S)}"
S3_BASE="s3://${ARTIFACT_BUCKET}/${PREFIX}/${BUILD_ID/://}"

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

RAW_S3_URI="$S3_BASE/$RAW_NAME"
PCR_S3_URI="$S3_BASE/pcr_measurements.json"
MANIFEST_S3_URI="$S3_BASE/manifest.json"

mkdir -p "$OUT_DIR"

# One document that ties the build, the source commit, the image and its PCRs together.
jq -n \
  --arg build_id "$BUILD_ID" \
  --arg build_arn "${CODEBUILD_BUILD_ARN:-}" \
  --arg build_url "${CODEBUILD_BUILD_URL:-}" \
  --arg source_version "${CODEBUILD_RESOLVED_SOURCE_VERSION:-}" \
  --arg source_repo "${CODEBUILD_SOURCE_REPO_URL:-}" \
  --arg raw_name "$RAW_NAME" \
  --arg raw_sha256 "$RAW_SHA256" \
  --argjson raw_size "$RAW_SIZE" \
  --arg raw_s3 "$RAW_S3_URI" \
  --arg pcr_s3 "$PCR_S3_URI" \
  --slurpfile pcr "$PCR_FILE" \
  '{
    build: { id: $build_id, arn: $build_arn, url: $build_url },
    source: { repo: $source_repo, resolved_version: $source_version },
    raw_image: { file: $raw_name, sha256: $raw_sha256, size_bytes: $raw_size, s3_uri: $raw_s3 },
    measurements_s3_uri: $pcr_s3,
    measurements: $pcr[0].Measurements
  }' > "$OUT_DIR/manifest.json"

aws s3 cp "$RAW_FILE" "$RAW_S3_URI" --no-progress
aws s3 cp "$PCR_FILE" "$PCR_S3_URI" --no-progress
aws s3 cp "$OUT_DIR/manifest.json" "$MANIFEST_S3_URI" --no-progress

{
  printf 'PCR4=%q\n' "$PCR4"
  printf 'PCR7=%q\n' "$PCR7"
  printf 'PCR12=%q\n' "$PCR12"
  printf 'PCR_HASH_ALGORITHM=%q\n' "$HASH_ALG"
  printf 'RAW_IMAGE_SHA256=%q\n' "$RAW_SHA256"
  printf 'RAW_IMAGE_S3_URI=%q\n' "$RAW_S3_URI"
  printf 'PCR_MEASUREMENTS_S3_URI=%q\n' "$PCR_S3_URI"
  printf 'MANIFEST_S3_URI=%q\n' "$MANIFEST_S3_URI"
} > "$OUT_DIR/exports.env"

echo "Published to $S3_BASE/"
cat "$OUT_DIR/manifest.json"
