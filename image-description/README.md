# 自訂 image description(選用)

這個目錄留空時,build 會直接使用 AWS 提供的範例:

```
/usr/share/kiwi-image-descriptions-examples/al2023/attestable-image-example
```

要自訂映像內容時,把範例整份複製進來再修改(上游在
https://github.com/amazonlinux/kiwi-image-descriptions-examples):

```
image-description/
├── *.kiwi 或 config.xml
├── edit_boot_install.sh    ← 必須保留
└── ...
```

`edit_boot_install.sh` 會在建置時對 UKI 執行 `nitro-tpm-pcr-compute`,
產生 `pcr_measurements.json`。少了它就沒有 PCR,build 會失敗。

只要目錄裡出現 `*.kiwi` 或 `config.xml`,build 就會改用這裡的 description。
