# attestable-ami-codebuild

Builds the raw disk image for an EC2 Attestable AMI with AWS CodeBuild, and
links each build to the image's reference measurements (PCR4 / PCR7 / PCR12).

## What it does

1. `install`: installs KIWI NG, the NitroTPM tools and the AWS sample image
   description on Amazon Linux 2023.
2. `build`: runs `kiwi-ng system build`, producing `image/*.raw` and
   `image/pcr_measurements.json`.
3. `post_build`:
   - uploads the raw image, `pcr_measurements.json` and `manifest.json` to
     `s3://<ARTIFACT_BUCKET>/builds/<project>/<build-uuid>/`
   - exports the PCRs and the image hash as the build's
     `exportedEnvironmentVariables`

## Files

| File | Purpose |
|---|---|
| `buildspec.yml` | CodeBuild phases and exported variables |
| `scripts/install-deps.sh` | Installs dependencies |
| `scripts/build-image.sh` | Runs KIWI and checks the outputs |
| `scripts/publish.sh` | Uploads to S3, writes the manifest and exported variables |
| `iam/codebuild-s3-policy.json` | S3 permissions to add to the CodeBuild service role |
| `image-description/` | Optional: your own KIWI image description |

## CodeBuild project settings

| Setting | Value |
|---|---|
| Source | GitHub (this repo) |
| Environment image | Managed image |
| Compute / Running mode | EC2 / Container |
| Operating system | Amazon Linux |
| Image | `aws/codebuild/amazonlinux-x86_64-standard:5.0` |
| Privileged | Enabled (required) |
| Compute | At least 4 vCPU / 8 GiB |
| Environment variable | `ARTIFACT_BUCKET` = your S3 bucket name |
| Buildspec | Use a buildspec file (default `buildspec.yml`) |
| Artifacts | No artifacts (the scripts upload to S3 themselves) |

The service role also needs the permissions in `iam/codebuild-s3-policy.json`
(replace `REPLACE_WITH_YOUR_BUCKET` with the bucket name first).

For an arm64 image, use `aws/codebuild/amazonlinux-aarch64-standard:3.0` with
an ARM compute type.

## Environment variables

| Variable | Required | Description |
|---|---|---|
| `ARTIFACT_BUCKET` | Yes | S3 bucket that receives the outputs |
| `ARTIFACT_PREFIX` | No | Key prefix inside the bucket, default `builds` |
| `SKIP_DEV_REMOUNT` | No | Set to `1` to skip remounting `/dev` |

## Getting the PCRs from a build

```bash
aws codebuild batch-get-builds --ids <project>:<build-uuid> \
  --query 'builds[0].{status:buildStatus,commit:resolvedSourceVersion,exported:exportedEnvironmentVariables}'
```

`exported` contains:

- `PCR4`, `PCR7`, `PCR12`, `PCR_HASH_ALGORITHM`
- `RAW_IMAGE_SHA256`, `RAW_IMAGE_S3_URI`
- `PCR_MEASUREMENTS_S3_URI`, `MANIFEST_S3_URI`

`manifest.json` puts the build ID, the commit, the raw image hash and the full
measurements in a single document.

## Troubleshooting

- **`no usable loop device`**: Privileged is not enabled on the project.
- **KIWI fails at a loop / partition / device-mapper step**: new device nodes
  do not appear in a container's `/dev`. `build-image.sh` mounts devtmpfs on
  `/dev` to work around this. If it still fails, switch Running mode to
  Instance (the build runs directly on EC2, without a container). Confirm that
  the image for that mode is Amazon Linux 2023 first, otherwise
  `install-deps.sh` stops with an error.
- **`this build needs Amazon Linux 2023`**: an AL2 or Ubuntu image was selected.
- **`AccessDenied` on the S3 upload**: the S3 policy is missing from the
  service role, or the bucket name does not match.

## Note on trust

`exportedEnvironmentVariables` are values the build reports about itself. They
are not signed. Anyone who can change the buildspec or the scripts can change
what is reported, so restrict write access to this repo and to the CodeBuild
project. If a third party must verify the measurements, rely on reproducible
builds or sign `pcr_measurements.json` separately.
