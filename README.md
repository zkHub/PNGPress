# PNGPress

PNGPress is a native macOS SwiftUI wrapper around `pngquant` and `oxipng`.

## Requirements

- macOS 13 or later
- Xcode 15 or later
- `pngquant` and `oxipng`

Install the command-line tools with Homebrew:

```sh
brew install pngquant oxipng
```

## Run

1. Open `PNGPress.xcodeproj`.
2. Select the `PNGPress` scheme and **My Mac**.
3. Build and run.

The app is intentionally not sandboxed because it launches Homebrew-installed
executables and works with files selected by the user. Compression is only
performed when the user clicks **Start Compression**; no build phase modifies
project resources.

## Compression pipeline

```text
pngquant --quality=65-90 --speed=1 --strip --force
oxipng -o 4 --strip safe
```

If pngquant cannot keep an image at or above quality 65 (exit status 99),
PNGPress preserves its colors and applies lossless OxiPNG optimization instead.

By default, compressed images are staged outside the source folder and packaged
into `PNGPress-Compressed.zip` beside the first selected image. Existing source
images are left unchanged. If that archive name already exists, PNGPress adds a
numeric suffix instead of replacing it.

The optional overwrite and output-folder modes remain available. Every image is
written to a temporary file first; the source or final destination is changed
only after the compression pipeline completes successfully.
