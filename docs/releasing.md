# Releasing

## Build the zip to publish

Run `scripts/build-release.sh`. It builds Hueline for Apple silicon and Intel, signs it with the Developer ID, uploads it to Apple for notarization, attaches Apple's ticket and makes `build/release/<version>/Hueline-<version>.zip`. It takes the version from `project.yml` and never replaces a finished zip. It prints the zip's SHA-256 for the release notes. It publishes nothing.

Keep the Mac unlocked while the script waits for Apple: Xcode cannot read its Apple account while the Mac is locked. The script gives up after an hour. `scripts/build-release.sh --continue` goes on waiting for the same upload; running the script without it would build and upload Hueline again.

It unpacks the finished zip again and stops with an error unless, for the app and every program inside it,

- both processor types are included,
- the entitlement list is empty,
- the signature is valid, from a Developer ID and from the same team,
- the Hardened Runtime is on and the signature has a secure timestamp,
- the binary contains no `/Users/` path, which would show the builder's user name,

and the app has the ticket attached and Gatekeeper accepts it as notarized.

Publish only this zip. To check it again, unpack it and run `scripts/build-release.sh --check-release <path to the app>`. An app that was moved with Finder can fail the signature check, because Finder adds its own information to the app's folder; Gatekeeper does not mind.

The script also adds the update feed's address and the public key, and refuses to build if the matching private key is not in the keychain. No other build has them: Debug and `--local` builds show no update controls and never go online. If you publish your own version of Hueline, use your own address and key; both are at the top of the script.

`scripts/build-release.sh --signed` builds the same app into `build/signed/`, but does not upload it to Apple. It is only for trying it on your own Mac.

Without an Apple account, `scripts/build-release.sh --local` builds an ad-hoc signed app for your own Mac. Its Hardened Runtime is off, because with an ad-hoc signature macOS would refuse to load Sparkle.

## Debug symbols

A published app contains no debug symbols, so a crash report from a user shows only addresses for Hueline's own code. The script keeps the symbols of every finished version in `symbols/Hueline-<version>.dSYM.zip` and stops if they are missing or do not belong to the app in the zip. After any change to the code or a new version of Xcode, the symbols of an older version cannot be made again.

**Never publish them**, not on GitHub Releases either: they contain the builder's user name. Git ignores the folder. Do not delete it together with `build/`, and keep a private copy somewhere else.

To read a crash report, unpack the file and take the load address of Hueline from the list "Binary Images" and an address from the crashed thread. Use `x86_64` for an Intel Mac:

`xcrun atos -arch arm64 -o dSYMs/Hueline.app.dSYM/Contents/Resources/DWARF/Hueline -l <load address> <address>`

## The lowest macOS version

Hueline needs **macOS 15** or later. The app gets this from `project.yml`, and `scripts/prepare-update.sh` copies it from the app into the update feed, so that Sparkle does not offer the update to a Mac with an older macOS. One place is written by hand for every release, the release notes: "Requires macOS 15 or later."

If the lowest version ever changes, change `project.yml`, the README, `CLAUDE.md` and this section together. The feed has only one entry, the newest version, so Macs that stay on the old macOS then get no more updates, unless the last version for them is kept as a second entry.

## Publish an update

Hueline reads its updates from `https://hueline.github.io/appcast.xml`, a signed list in the repository `hueline/hueline.github.io`. The zips are on GitHub Releases. Beta versions use the same list as all others, so everyone gets every new version.

**The order matters.** If the list came first, Hueline would offer an update that nobody can download.

1. Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`. Sparkle compares only the second one, the build number; it must be a whole number and higher than in every version before.
2. Build the zip with `scripts/build-release.sh`.
3. Write the release notes into a Markdown file and run `scripts/prepare-update.sh build/release/<version>/Hueline-<version>.zip <notes.md>`. It checks the zip again, compares the build number with the published list, signs the zip and writes the signed list to `build/update/appcast.xml`. macOS asks for the login password, because the script uses the update signing key. It publishes nothing.
4. Create the GitHub release with the tag `v<version>` and upload exactly this zip. Never replace a published zip: its signature is in the list.
5. Run `scripts/prepare-update.sh --check-download`. It downloads the zip without a GitHub account and compares it with the signature. Go on only if it passes.
6. Copy `build/update/appcast.xml` into `hueline/hueline.github.io`, commit and push. Never edit the file by hand: any change breaks the signature, and Hueline rejects the list.
7. Wait until the new list is online; GitHub Pages can take about ten minutes. Then try "Check for Updates…" in the previous version.

`scripts/prepare-update.sh --empty` makes a signed list without any version. With it, Hueline says "You're up to date!"; without any list it would show an error.

The address is part of every published app and must never change. The name of the GitHub organization is part of it.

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
3. `scripts/build-update-test.sh` builds version 0.0.1, version 0.0.2 and, with `scripts/prepare-update.sh`, the signed feed into `build/sparkle-test/`. Both apps are ad-hoc signed and go through `scripts/build-release.sh --check`.
4. `scripts/serve-update-test.py` serves them at `http://localhost:8017` and prints every request with its headers. Leave it running.
5. Open that address in the browser, download 0.0.1, move it to `/Applications` and open it.
6. Settings → "Check for Updates…" → install. The app must reopen as 0.0.2 with the same theme and Intensity.
7. Clean up: quit the test app and move it to the Trash, stop the server with Ctrl-C, delete `build/sparkle-test/`, and delete the test key in Keychain Access (search for "hueline-test", and delete nothing else).

## With the published app

The test above uses an ad-hoc signed app. This one updates the finished, notarized version, with the real update signing key, to a trial version that is never published. It replaces the Hueline in `/Applications` and uses its settings.

1. `scripts/build-release.sh --trial <version> <build number>` builds the same code with higher numbers and uploads it to Apple. Never use these two numbers for a published version.
2. `scripts/prepare-update.sh --trial build/release/<version>/Hueline-<version>.zip <notes.md>` puts the zip and a signed feed for this Mac into `build/update-trial/`.
3. Serve it: `scripts/serve-update-test.py build/update-trial`
4. Send Hueline there for the time of the test: `defaults write io.github.hueline.Hueline SUFeedURL http://localhost:8017/appcast.xml`
5. Settings → "Check for Updates…" → install.
6. Clean up: stop the server, remove the address with `defaults delete io.github.hueline.Hueline SUFeedURL`, install the finished version again, and delete the trial version's folder in `build/release/`, its file in `symbols/` and `build/update-trial/`.
