# Safe for iOS

Safe for iPhone and iPad: offline key management, transaction and multisig
signing, secrets and TOTP for Freecash. The third Safe, beside Safe for
Android and Safe for macOS; backups and transaction documents are exchanged
with both.

Safe makes no network connection. Keep the device offline.

## Building

The cryptography, storage and transaction code are the Swift packages of
Freer for macOS, referenced by path. Check the two out like this:

    MacApp/FreerForMac/         https://github.com/nobodyoffc/freer-mac
    iosapp/safeforios/          this repository

Then open `Safe.xcodeproj` in Xcode (16 or later) and run on an iOS 17+
simulator, or run `tools/build.sh`. `CLAUDE.md` describes how the project is
organised.
