# Custom image description (optional)

While this directory is empty, the build uses the AWS sample description:

```
/usr/share/kiwi-image-descriptions-examples/al2023/attestable-image-example
```

To customize the image, copy the whole sample here and edit it (upstream:
https://github.com/amazonlinux/kiwi-image-descriptions-examples):

```
image-description/
├── *.kiwi or config.xml
├── edit_boot_install.sh    <- must be kept
└── ...
```

`edit_boot_install.sh` runs `nitro-tpm-pcr-compute` against the UKI at build
time and writes `pcr_measurements.json`. Without it there are no PCRs and the
build fails.

As soon as this directory contains a `*.kiwi` file or `config.xml`, the build
uses the description here instead of the sample.
