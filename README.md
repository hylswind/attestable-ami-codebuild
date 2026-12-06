# attestable-ami-codebuild

用 AWS CodeBuild 建置 EC2 Attestable AMI 的 raw disk image,並把該次 build
與 image 的參考量測值(PCR4 / PCR7 / PCR12)連結起來。

## 這個專案做什麼

1. `install`:在 Amazon Linux 2023 上安裝 KIWI NG、NitroTPM 工具與 AWS 範例 image description。
2. `build`:執行 `kiwi-ng system build`,產生 `image/*.raw` 與 `image/pcr_measurements.json`。
3. `post_build`:
   - 上傳 raw image、`pcr_measurements.json`、`manifest.json` 到
     `s3://<ARTIFACT_BUCKET>/builds/<project>/<build-uuid>/`
   - 把 PCR 與 image 雜湊匯出成 build 的 `exportedEnvironmentVariables`

## 檔案

| 檔案 | 用途 |
|---|---|
| `buildspec.yml` | CodeBuild 建置流程與匯出變數 |
| `scripts/install-deps.sh` | 安裝相依套件 |
| `scripts/build-image.sh` | 執行 KIWI 並檢查輸出 |
| `scripts/publish.sh` | 上傳 S3、產生 manifest 與匯出變數 |
| `iam/codebuild-s3-policy.json` | 要加到 CodeBuild service role 的 S3 權限 |
| `image-description/` | 選用:放自訂的 KIWI image description |

## CodeBuild 專案設定

| 項目 | 值 |
|---|---|
| Source | GitHub(這個 repo) |
| Environment image | Managed image |
| Compute / Running mode | EC2 / Container |
| Operating system | Amazon Linux |
| Image | `aws/codebuild/amazonlinux-x86_64-standard:5.0` |
| Privileged | 勾選(必要) |
| Compute | 至少 4 vCPU / 8 GiB |
| Environment variable | `ARTIFACT_BUCKET` = 你的 S3 bucket 名稱 |
| Buildspec | Use a buildspec file(預設 `buildspec.yml`) |
| Artifacts | No artifacts(腳本自己上傳到 S3) |

Service role 需額外加上 `iam/codebuild-s3-policy.json` 的權限
(先把 `REPLACE_WITH_YOUR_BUCKET` 換成 bucket 名稱)。

要建 arm64 映像時,改用 `aws/codebuild/amazonlinux-aarch64-standard:3.0` 與 ARM 運算類型。

## 環境變數

| 變數 | 必要 | 說明 |
|---|---|---|
| `ARTIFACT_BUCKET` | 是 | 存放輸出的 S3 bucket |
| `ARTIFACT_PREFIX` | 否 | bucket 內的前綴,預設 `builds` |
| `SKIP_DEV_REMOUNT` | 否 | 設為 `1` 時不重新掛載 `/dev` |

## 從 build 查到 PCR

```bash
aws codebuild batch-get-builds --ids <project>:<build-uuid> \
  --query 'builds[0].{status:buildStatus,commit:resolvedSourceVersion,exported:exportedEnvironmentVariables}'
```

`exported` 會包含:

- `PCR4`、`PCR7`、`PCR12`、`PCR_HASH_ALGORITHM`
- `RAW_IMAGE_SHA256`、`RAW_IMAGE_S3_URI`
- `PCR_MEASUREMENTS_S3_URI`、`MANIFEST_S3_URI`

`manifest.json` 則把 build ID、commit、raw image 雜湊與完整量測值放在同一份文件裡。

## 疑難排解

- **`no usable loop device`**:專案沒有勾 Privileged。
- **KIWI 在 loop / partition / device-mapper 步驟失敗**:容器內的 `/dev`
  不會自動出現新裝置節點,`build-image.sh` 會先把 devtmpfs 掛到 `/dev` 來處理。
  若仍失敗,可改用 Running mode = Instance(直接在 EC2 上執行,不經容器);
  但要先確認該模式的映像是 Amazon Linux 2023,否則 `install-deps.sh` 會直接報錯。
- **`this build needs Amazon Linux 2023`**:選到 AL2 或 Ubuntu 映像了。
- **`AccessDenied` 上傳 S3**:service role 沒加 S3 權限,或 bucket 名稱不符。

## 注意

`exportedEnvironmentVariables` 是 build 自行回報的值,沒有簽章。
能修改 buildspec 或腳本的人就能改變回報內容,所以請控管這個 repo 與
CodeBuild 專案的寫入權限;需要讓第三方驗證時,應以可重現建置或另外簽署
`pcr_measurements.json` 作為依據。
