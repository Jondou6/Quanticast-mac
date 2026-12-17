# QuantiCast for Mac 0.3, Safari 1.0, and iPhone and iPad 0.1

Recording and trimming, Snap (screenshots and markup) and Guide (automatic step guides). Needs macOS 14 or later, on Apple silicon or Intel.

## Build

1. Once only, in Terminal: `xcode-select --install`
2. In Terminal, type `bash `, drag `build.command` from this folder into the window, and press Return.

That makes `dist/QuantiCast.dmg` and opens its folder. Drag QuantiCast to Applications. If the build stops, send back `build.log`.

To share it with other Macs it has to be signed with your Apple Developer ID and notarized:
`SIGN="Developer ID Application: Your Name (TEAMID)" ./build.command`, then `xcrun notarytool submit`.

## First start

macOS asks to allow screen recording, then wants QuantiCast reopened, and asks for the microphone. Guide also asks for Accessibility, which lets it read button names; without it you write the step names yourself. Without a signing identity macOS can ask again after each new build.

## Safari extension

It is inside the Mac app. Move QuantiCast to Applications, open it once, then choose QuantiCast, Safari Extension and turn it on. Until the app is signed with your Apple Developer ID, Safari hides it unless you choose Develop, Allow Unsigned Extensions each time Safari starts.
`Support/Safari/Resources` is the `out/safari` folder of the web source (QuantiCast-Web-source.zip): change it there, not here. `bash Checks/safari/run.sh` tests it in Apple's web engine (macOS 15.4 or later).

## iPhone and iPad app

1. `brew install xcodegen`, then `cd iOS && xcodegen && open QuantiCast.xcodeproj` (needs Xcode).
2. In Signing & Capabilities choose your team for QuantiCast, Broadcast and Safari. All three share the app group `group.com.quantisheet.quanticast`.
3. To try it, run it on a connected iPhone or iPad. Screen recording does not work in the simulator.
4. For testers or the App Store: Product, Archive, then Distribute App. Raise `CURRENT_PROJECT_VERSION` in `iOS/project.yml` each time.

`bash iOS/check.sh` builds it and walks through it on a simulated iPhone and iPad.

## What is where

- `Sources/CCore`: crash repair and lossless trimming, the same code as on Windows
- `Sources/QuantiCore`: sound mixing and sync, settings, file names
- `Sources/QuantiMarkup`: drawing on pictures, undo, PDF export
- `Sources/QuantiCast`: the Mac app (capture, windows, area picker, trim, click recorder)
- `Sources/QuantiPhone`: the recorder for iPhone and iPad
- `iOS`: the iPhone and iPad app, its broadcast helper and its tests
- `swift run coretest [recording.mp4]` and `swift run mactest` check everything but the app itself
- `QuantiCast --samples <folder>` saves a picture of every window, with made-up content

## Not here yet

Drawing on the screen while recording.
