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
pngquant --quality=70-90 --speed=1 --strip --force
oxipng -o 4 --strip safe
```

Each image is written to a temporary sibling file first. The source or final
destination is changed only after both tools succeed.
