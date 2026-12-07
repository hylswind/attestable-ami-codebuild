# attestable-ami-codebuild

Builds the raw disk image for an EC2 Attestable AMI with AWS CodeBuild, and
links each build to the image's reference measurements (PCR4 / PCR7 / PCR12).

## What it does

1. `install`: installs KIWI NG, the NitroTPM tools and the AWS sample image
   description on Amazon Linux 2023.
2. `build`: runs `kiwi-ng system build`, producing `image/*.raw` and
   `image/pcr_measurements.json`.
3. `post_build`: collects the outputs into `out/` and exports the PCRs and the
   image hash as the build's `exportedEnvironmentVariables`.
4. CodeBuild uploads `out/` as the build artifact (a zip) and records the
   artifact's SHA-256 on the build.

The artifact contains:

| File | Content |
|---|---|
| `*.raw` | The raw disk image |
| `pcr_measurements.json` | Reference measurements written by `nitro-tpm-pcr-compute` |
| `manifest.json` | Build ID, source commit, raw image hash and the measurements |

## Why the artifact is uploaded by CodeBuild

The exported variables and the log lines are values the build reports about
itself. The artifact checksum is different: CodeBuild computes it over the
bytes it uploaded. That gives a chain that does not depend on self-reported
values:

    build record (commit, settings)
      -> artifact SHA-256 (computed by CodeBuild)
        -> raw image inside the artifact
          -> PCRs (anyone can recompute them from the image's UKI)

The checksum is also available on the project's public build page, which does
not show exported variables.

## Files

| File | Purpose |
|---|---|
| `buildspec.yml` | CodeBuild phases, exported variables and the artifact definition |
| `scripts/install-deps.sh` | Installs dependencies |
| `scripts/build-image.sh` | Runs KIWI and checks the outputs |
| `scripts/collect-outputs.sh` | Fills `out/`, writes the manifest and exported variables |
| `iam/codebuild-s3-policy.json` | S3 permissions for the CodeBuild service role |
| `image-description/` | Optional: your own KIWI image description |

## CodeBuild project settings

| Setting | Value |
|---|---|
| Source | GitHub (this repo) |
| Environment image | Managed image |
| Compute / Running mode | EC2 / Container |
| Operating system | Amazon Linux |
| Image | `aws/codebuild/amazonlinux-x86_64-standard:6.0` (or `5.0`) |
| Host kernel | Amazon Linux 2023 (Linux kernel 6) |
| Privileged | Enabled (required) |
| Compute | At least 4 vCPU / 8 GiB |
| Environment variables | None |
| Buildspec | Use a buildspec file (default `buildspec.yml`) |

Artifacts:

| Setting | Value |
|---|---|
| Type | Amazon S3 |
| Bucket name | Your bucket |
| Name | `image.zip` |
| Path | `builds` |
| Namespace type | Build ID |
| Artifacts packaging | Zip (required for the checksum) |

This stores each build at `s3://<bucket>/builds/<build-id>/image.zip`.

The service role needs the permissions in `iam/codebuild-s3-policy.json`
(replace `REPLACE_WITH_YOUR_BUCKET` first). If the console manages the service
role for you, it adds equivalent permissions when you save the Artifacts
settings.

For an arm64 image, use `aws/codebuild/amazonlinux-aarch64-standard:3.0` with
an ARM compute type.

## Reading the result

With AWS credentials:

```bash
aws codebuild batch-get-builds --ids <project>:<build-uuid> --no-cli-pager \
  --query 'builds[0].{status:buildStatus,commit:resolvedSourceVersion,artifact:artifacts,exported:exportedEnvironmentVariables}'
```

- `artifact.location` and `artifact.sha256sum`: where the zip is and its hash
- `exported`: `PCR4`, `PCR7`, `PCR12`, `PCR_HASH_ALGORITHM`, `RAW_IMAGE_FILE`,
  `RAW_IMAGE_SHA256`

Without credentials, if public build access is enabled on the project: open the
public project URL, pick the build, and use the Artifacts tab to download the
zip and read its checksum. The PCRs are in the build log and in
`manifest.json` inside the zip.

## Verifying an image

1. Check the build record: expected repo and commit, no buildspec override, no
   secondary sources, no extra environment variables, expected build image.
2. Download the artifact and compare its SHA-256 with the one CodeBuild
   recorded.
3. Unzip it and compare the raw image's SHA-256 with `manifest.json`.
4. Optionally recompute the PCRs from the image's UKI with
   `nitro-tpm-pcr-compute` and compare them with `pcr_measurements.json`.

Builds are not reproducible: two builds of the same commit produce different
images and a different PCR4. Always refer to a specific build ID, not just a
commit.

## Troubleshooting

- **`no usable loop device`**: Privileged is not enabled on the project.
- **KIWI fails at a loop / partition / device-mapper step**: new device nodes
  do not appear in a container's `/dev`. `build-image.sh` mounts devtmpfs on
  `/dev` to work around this. Make sure the host kernel is Amazon Linux 2023.
- **`this build needs Amazon Linux 2023`**: an AL2 or Ubuntu image was selected.
- **`UPLOAD_ARTIFACTS` fails with `AccessDenied`**: the service role is missing
  the S3 permissions, or the bucket name does not match.
- **No `sha256sum` on the build**: Artifacts packaging is not set to Zip.

## Notes

- With public build access enabled, the artifact (including the raw image) can
  be downloaded by anyone, and the build log and the initiator's identity are
  public as well.
- `exportedEnvironmentVariables` and log output are reported by the build
  itself and are not signed. Restrict write access to this repo and to the
  CodeBuild project.
