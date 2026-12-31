# Filmish

A personal native macOS SwiftUI front end for the frame-accurate
`filmish.sh` FFmpeg workflow. Technically a movie, probably.

**Requires macOS 26 or later on a Mac with Apple silicon (arm64).**

Version 1.2.6 (build 9) adds MOV export, optional stereo audio and an ERR preset with source warnings and sRGB to Rec. 709 conversion. It supports individual image selection, Finder drag and drop,
and Remove All. It also verifies the new MP4 before replacing an existing file.
It reduces temporary storage during export, loads thumbnails asynchronously,
and supports smaller windows. Use Option-Command-Up or Option-Command-Down
to move the selected image. The progress indicator tracks preparation,
encoding, and final verification.

Filmish sorts images alphabetically, checks every image dimension, supports
24/25/30 fps, and gives every image boundary its own FFmpeg transition type and
decimal-second duration. All times are rounded internally to the nearest video
frame. **Use the same fade between all images** links the row controls so one
edit updates them all; turning it off allows individual fades. Fade-in from
black, fade-out to black, and between-image fades default to 1.0 seconds.
All enabled fades occupy their own part of the fixed total timeline and are
therefore excluded from the images' clear display times.

Each image also has an optional **Clear Display** time, which does not include
its fades. Leave it blank for Auto; the app distributes the remaining timeline
across all Auto images and shows the calculated actual clear time beside every
image. Fixed times that cannot fit produce an error before rendering.

The image list includes thumbnails and supports drag-and-drop playback order.
Rescanning preserves the custom order and appends newly discovered images;
it also preserves individual fade settings. **Reset to Alphabetical** restores
natural filename order. Each row also has a **Remove** button that excludes the
image from the current slideshow without deleting the original file.

Tab and Shift-Tab follow the macOS keyboard navigation settings.
Use **Add Images…** (Shift-Command-O) or drop files from Finder into the window.
Files from different folders can be combined. **Remove All** clears the slideshow
and keeps your original files. Every
window action is also available from the native macOS menu bar, including
removing the selected image from the slideshow.

## Export profiles and soundtrack

**None** is the default for digital displays. It keeps the original image dimensions.
Use the Format picker to export H.264 video in MP4 (default) or QuickTime MOV.
Switching formats preserves the output folder and file name stem.

**ERR** is a working preset based on the supplied cultural announcement guide.
Confirm the actual delivery requirements with ERR before submission. This preset
requires 1920 × 1080 images and a maximum of 20 seconds. It outputs ProRes 422
10-bit MOV at 25 fps, upper field first (50 fields/s), limited-range Rec. 709.
Switching back to None restores the previous frame rate and container.

For ERR, supply opaque 16-bit RGB PNG or lossless RGB TIFF artwork in sRGB.
The image list flags missing or non-sRGB profiles, non-RGB color, lower or
unknown bit depth, alpha channels and JPEG sources. These are advisory.
Convert other color spaces (including Display P3) to sRGB in the design app.
The worker assumes sRGB and does not perform arbitrary ICC profile conversion.
It linearizes the input, applies the Rec. 709 transfer curve and converts to
limited-range BT.709 YCbCr. Run `python3 Tests/err-color.py` to compare
decoded ProRes color patches with calculated reference values.

Audio is optional. Add one stereo PCM WAV (16 or 24 bit) or AAC (.aac or .m4a)
using Add Audio or Finder. ERR accepts only a 48 kHz 24-bit stereo WAV when audio
is included. Audio begins at frame zero. Longer tracks block export. Shorter WAVs
are padded with silence and shorter AAC tracks end early. No loudness adjustment
is applied. Verify loudness and graphic safe areas separately.

## Versioning

Every new user-facing packaged `Filmish.app` build increments the third version
component: `1.2.1`, `1.2.2`, and so on. Test builds and intermediate compiles do
not change the version. When a new base version is explicitly declared, such as
`1.3`, that release uses `1.3` and subsequent packaged builds continue with
`1.3.1`, `1.3.2`, and so on. `CFBundleVersion` also increments for every
user-facing packaged build. The current release is `1.2.6`; the next packaged
build will be `1.2.7` unless a new base version is declared first.

## Open in Xcode

Open `Filmish.xcodeproj`, select the shared **Filmish** scheme and **My Mac**, then
use **Product > Run** or **Product > Test**. The project contains a native macOS
Application target, a Unit Test target, the app icon asset catalog, `Info.plist`,
and the bundled `filmish.sh` worker. `Package.swift` remains available for quick
Swift Package command-line tests, but the Xcode project is the canonical app
build definition.

## Build the app

```bash
./Packaging/package_app.sh
```

The signed development build is created at `dist/Filmish.app`.
The packaging script builds the shared Xcode scheme, copies its Release product
to `dist/Filmish.app`, and applies an ad-hoc signature for local distribution.

The app expects Homebrew FFmpeg at `/opt/homebrew/bin/ffmpeg` and
`/opt/homebrew/bin/ffprobe`, with `/usr/local/bin` as a fallback.

Install FFmpeg on a new Mac before running the app:

```bash
brew install ffmpeg
```

At launch, the app checks for both `ffmpeg` and `ffprobe`. If either tool is
missing, it shows the command above, links to the official Homebrew and FFmpeg
formula pages, disables rendering, and provides a **Check Again** button. The
terminal script performs the same check and prints the installation steps
before exiting.
