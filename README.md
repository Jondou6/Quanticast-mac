# QuantiCast for Mac 0.3, Safari 1.0, and iPhone and iPad 0.1

Recording and trimming, Snap (screenshots and markup) and Guide (automatic step guides). Needs macOS 14 or later, on Apple silicon or Intel.

## Build

1. Once only, in Terminal: `xcode-select --install`
2. In Terminal, type `bash `, drag `build.command` from this folder into the window, and press Return.

That makes `dist/QuantiCast.dmg` and opens its folder. Drag QuantiCast to Applications. If the build stops, send back `build.log`.

To share it with other Macs it has to be signed with your Apple Developer ID and notarized:
`SIGN="Developer ID Application: Your Name (TEAMID)" ./build.command`, then `xcrun notarytool submit`.

## Signing and TestFlight (on GitHub, no Mac needed)

Two workflows in the Actions tab do the signing on GitHub's Macs. Start either with Run workflow, or push a tag.

- **Mac signed release** (tag `mac-v…`): builds the Mac app, signs it and the Safari extension with Developer ID, has Apple notarize it, staples it, and leaves a notarized `QuantiCast.dmg` under the run's Artifacts.
- **iPhone and iPad to TestFlight** (tag `ios-v…`): builds the app with its Broadcast and Safari extensions on Xcode 27 (iOS 27 SDK), signs it for the App Store and uploads it to TestFlight. The build number is the run number unless you type one. Each run makes its own Apple Distribution certificate and App Store profiles through the API key and revokes them at the end (uploaded builds are not affected). The app `com.quantisheet.quanticast` must already exist in App Store Connect, and once only, at developer.apple.com, the App Group `group.com.quantisheet.quanticast` must be registered and ticked on `com.quantisheet.quanticast`, `.broadcast` and `.safari` (Apple's API cannot do that part).

Repository secrets (Settings, Secrets and variables, Actions):

| Secret | What goes in it | Used by |
|---|---|---|
| `APPLE_TEAM_ID` | The 10-character Team ID (developer.apple.com, Membership) | both |
| `ASC_KEY_ID` | Key ID of an App Store Connect API key (Users and Access, Integrations, Team Keys) with the **Admin** role | both |
| `ASC_ISSUER_ID` | Issuer ID shown above that list of keys | both |
| `ASC_KEY_P8` | The whole text of the downloaded `AuthKey_XXXX.p8`, including the BEGIN and END lines | both |
| `MAC_DEVELOPER_ID_P12` | The Developer ID Application certificate and its private key as a `.p12`, base64-encoded on one line | Mac |
| `MAC_DEVELOPER_ID_P12_PASSWORD` | The password the `.p12` was exported with | Mac |

The key needs Admin so the workflow can create the App Store certificate and profiles. Only the Account Holder can make a Developer ID Application certificate. Without a Mac, make it with openssl:

```
openssl req -new -newkey rsa:2048 -nodes -keyout devid.key -out devid.csr -subj "/CN=QuantiCast Developer ID"
# Upload devid.csr at developer.apple.com, Certificates, +, Developer ID Application (G2 Sub-CA). Download developerID_application.cer.
openssl x509 -inform DER -in developerID_application.cer -out devid.pem
openssl pkcs12 -export -legacy -inkey devid.key -in devid.pem -out devid.p12 -passout pass:CHOOSE_A_PASSWORD   # drop -legacy if openssl says it is unknown
base64 -w0 devid.p12   # on a Mac: base64 -i devid.p12 | tr -d '\n'
```

Then delete `devid.key` and `devid.p12` from that computer, or keep them somewhere safe.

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
