# Releasing

## Build the zip to publish

Run `scripts/build-release.sh`. It builds Hueline for Apple silicon and Intel, signs it with the Developer ID, uploads it to Apple for notarization, attaches Apple's ticket and makes `build/release/Hueline-<version>.zip`. It prints the zip's SHA-256 for the release notes. It publishes nothing.

Keep the Mac unlocked while the script waits for Apple: Xcode cannot read its Apple account while the Mac is locked. The script gives up after an hour. `scripts/build-release.sh --continue` goes on waiting for the same upload; running the script without it would build and upload Hueline again.

It unpacks the finished zip again and stops with an error unless, for the app and every program inside it,

- both processor types are included,
- the entitlement list is empty,
- the signature is valid, from a Developer ID and from the same team,
- the Hardened Runtime is on and the signature has a secure timestamp,
- the binary contains no `/Users/` path, which would show the builder's user name,

and the app has the ticket attached and Gatekeeper accepts it as notarized.

Publish only this zip. To check it again, unpack it and run `scripts/build-release.sh --check-release <path to the app>`. An app that was moved with Finder can fail the signature check, because Finder adds its own information to the app's folder; Gatekeeper does not mind.

Without an Apple account, `scripts/build-release.sh --local` builds an ad-hoc signed app for your own Mac. Its Hardened Runtime is off, because with an ad-hoc signature macOS would refuse to load Sparkle.

## The lowest macOS version

Hueline needs **macOS 15** or later. The app itself gets this from `project.yml`; two other places are written by hand for every release:

- **Release notes:** "Requires macOS 15 or later."
- **Update feed (appcast):** `<sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>` in every entry. With it, Sparkle does not offer the update to a Mac with an older macOS. `scripts/build-update-test.sh` writes the same line into the test feed.

If the lowest version ever changes, change `project.yml`, that script, the README, `CLAUDE.md` and this section together.

## From a development build to the published version

Before you turn on "Launch at login" in a published version, remove Hueline from System Settings → General → Login Items. Turning the switch off in the development build is not enough: macOS keeps the entry, switched off, and it still blocks the other version.

macOS ties the login item of an ad-hoc signed build to that exact build. While it exists, the published version gets "Operation not permitted". The same happens the other way round.

## Set up signing (once per Mac)

1. The Developer ID Application certificate and its private key must be in the login keychain. Only one certificate of the team may be there; the script stops if it finds two.
2. Copy `Signing.local.xcconfig.example` to `Signing.local.xcconfig` and put the Team ID there. Git ignores this file.
3. During the first signature macOS asks for the login password, because `codesign` wants to use the private key. "Always Allow" stops it from asking for every program.

The Team ID and the name in the certificate are part of every published app's signature, and anyone can read them there. They still never go into the repository.

# Test an update

Tries a whole update, from download to restart, on one Mac: an app called "Hueline Update Test" (its own bundle ID and settings), a test key and a server only this Mac can reach. Never use the real key for it.

1. Build Hueline once, so that the signing tools are there.
2. Create a test key: `build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys --account hueline-test`
3. `scripts/build-update-test.sh` builds version 0.0.1, version 0.0.2 and the signed feed into `build/sparkle-test/`. Both apps are ad-hoc signed and go through `scripts/build-release.sh --check`.
4. `scripts/serve-update-test.py` serves them at `http://localhost:8017` and prints every request with its headers. Leave it running.
5. Open that address in the browser, download 0.0.1, move it to `/Applications` and open it.
6. Settings → "Check for Updates…" → install. The app must reopen as 0.0.2 with the same theme and Intensity.
7. Clean up: quit the test app and move it to the Trash, stop the server with Ctrl-C, delete `build/sparkle-test/`, and delete the test key in Keychain Access (search for "hueline-test", and delete nothing else).
