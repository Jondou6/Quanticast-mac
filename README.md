# QuantiCast for Mac, 0.1

First version: recording and trimming. Needs macOS 14 or later, on Apple silicon or Intel.

## Build

1. Once only, in Terminal: `xcode-select --install`
2. In Terminal, type `bash `, drag `build.command` from this folder into the window, and press Return.

That makes `dist/QuantiCast.dmg` and opens its folder. Drag QuantiCast to Applications. If the build stops, send back `build.log`.

To share it with other Macs it has to be signed with your Apple Developer ID and notarized:
`SIGN="Developer ID Application: Your Name (TEAMID)" ./build.command`, then `xcrun notarytool submit`.

## First start

macOS asks to allow screen recording, then wants QuantiCast reopened, and asks for the microphone. Without a signing identity it can ask again after each new build.

## What is where

- `Sources/CCore`: crash repair and lossless trimming, the same code as on Windows
- `Sources/QuantiCore`: sound mixing and sync, settings, file names
- `Sources/QuantiCast`: the Mac app (capture, window, area picker, trim)
- `swift run coretest [recording.mp4]` checks the first two

## Not here yet

Snap, Guide, and drawing on the screen.
