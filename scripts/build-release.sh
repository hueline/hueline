#!/usr/bin/env bash
# Builds the zip to publish: Hueline (Release) for Apple silicon and Intel,
# signed with a Developer ID and notarized by Apple, in ./build/release/<version>.
# The app is uploaded to Apple for notarization. Nothing is published.
#
# Stops with an error unless, for the app and everything inside it,
#   - both processor types are included
#   - the entitlement list is empty
#   - the signature is valid, from a Developer ID and from the same team
#   - the Hardened Runtime is on and the signature has a secure timestamp
#   - no binary contains a /Users/ path (it would show the builder's name)
# and the app has the update feed's address and public key, Apple's notarization
# ticket attached and passes Gatekeeper.
#
# Keeps the debug symbols (dSYM) of every finished version in ./symbols, to read
# crash reports. They contain the builder's user name: never publish them.
#
# Needs a Developer ID Application certificate and the update signing key in the
# keychain and the Team ID in Signing.local.xcconfig (see docs/releasing.md).
#
# Only this script adds the feed's address and public key, and only to a signed
# build. All other builds cannot check for updates and never go online.
#
# Usage: scripts/build-release.sh                  the zip to publish
#        scripts/build-release.sh --continue [version]  go on waiting for Apple
#                                                  after an upload, without a new one
#        scripts/build-release.sh --trial <version> <build number>  the same code
#                                                  with another version, to try an
#                                                  update; never publish it
#        scripts/build-release.sh --signed         the same app, but not uploaded to
#                                                  Apple; to try it on this Mac
#        scripts/build-release.sh --local          only build, no Apple account
#                                                  needed; do not publish it
#        scripts/build-release.sh --check <app>    check an app built locally
#        scripts/build-release.sh --check-release <app>  check a published app
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCHITECTURES="arm64 x86_64"
SIGNING="$ROOT/Signing.local.xcconfig"
# The folder of one version, see use_version. --signed has its own.
OUT=""
ARCHIVE=""
# The debug symbols of finished versions. Not in ./build, which can be deleted.
SYMBOLS="$ROOT/symbols"
# Build settings that replace the version in project.yml, for --trial.
VERSION_SETTINGS=()
# Built into every published app. The address must never change: installed
# versions keep asking there. The public key belongs to the private key in the
# maintainer's keychain (account "hueline"). A fork needs its own of both.
FEED_URL="https://hueline.github.io/appcast.xml"
PUBLIC_KEY="DeWl+PNGvDkh7DtK8tqU0fBnlr6Nd5AUxUv+Of+Ieo4="
KEY_ACCOUNT="hueline"
KEY_TOOL="$ROOT/build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys"
# How long to wait for Apple, in minutes.
NOTARIZATION_LIMIT=60

fail() { echo "ERROR: $*" >&2; exit 1; }

usage() { fail "Usage: $0 [--continue [version] | --trial <version> <build number> | --signed | --local | --check <app> | --check-release <app>]"; }

# Every version has its own folder, so that no build deletes another version.
use_version() {
  local version="${1:-$(sed -n -E 's/^ *MARKETING_VERSION: "([^"]+)"$/\1/p' "$ROOT/project.yml")}"
  [[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || fail "Not a version: $version"
  OUT="$ROOT/build/release/$version"
  ARCHIVE="$OUT/Hueline.xcarchive"
}

# Prints every binary in the app, separated by zero bytes.
binaries() {
  local file
  find "$1" -type f -print0 | while IFS= read -r -d '' file; do
    if lipo -archs "$file" >/dev/null 2>&1; then printf '%s\0' "$file"; fi
  done
}

# Prints the entitlements of one binary for one processor type.
entitlements() {
  codesign --display --entitlements - --xml --architecture "$2" "$1" 2>/dev/null
}

# What every build has to pass, with or without an Apple account.
check() {
  local app="$1" name binary file architecture list status count=0
  [ -f "$app/Contents/Info.plist" ] || fail "No app at $app"
  name="$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")"
  binary="$app/Contents/MacOS/$name"
  [ -f "$binary" ] || fail "No binary at $binary"
  echo "==> Checking $app"

  while IFS= read -r -d '' file; do
    count=$((count + 1))
    for architecture in $ARCHITECTURES; do
      lipo "$file" -verify_arch "$architecture" || fail "${file#"$app/"} does not contain $architecture"
    done
    status=0
    LC_ALL=C grep -a -q "/Users/" "$file" || status=$?
    case "$status" in
      0) fail "${file#"$app/"} contains a /Users/ path" ;;
      1) ;;
      *) fail "Cannot search ${file#"$app/"}" ;;
    esac
  done < <(binaries "$app")
  # The app, and Sparkle with its helper tools.
  [ "$count" -ge 2 ] || fail "Expected the app and Sparkle, found $count binaries"
  echo "    Processor types: $ARCHITECTURES ($count binaries)"
  echo "    /Users/ paths: none"

  # Before the entitlements: codesign prints none for an unsigned app either.
  codesign --verify --deep --strict --all-architectures "$app" || fail "The signature is not valid"
  echo "    Signature: valid"

  for architecture in $ARCHITECTURES; do
    list="$(entitlements "$app" "$architecture")" || fail "Cannot read the entitlements ($architecture)"
    case "$list" in
      *"<key>"*) fail "The entitlement list is not empty ($architecture): $list" ;;
    esac
  done
  echo "    Entitlements: none"
}

# The team in Signing.local.xcconfig. Messages never show it.
read_team() {
  [ -f "$SIGNING" ] || fail "No Signing.local.xcconfig, see docs/releasing.md. To build without an Apple account: $0 --local"
  TEAM="$(sed -n -E 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*([A-Z0-9]{10})[[:space:]]*$/\1/p' "$SIGNING")"
  [ "${#TEAM}" -eq 10 ] && [ "$TEAM" != "YOURTEAMID" ] || fail "Signing.local.xcconfig contains no valid Team ID"
}

# What Apple asks for, checked for every binary and processor type.
check_developer_id() {
  local app="$1" file part architecture list details requirement
  # Apple's own definition of a Developer ID Application signature, plus the team.
  requirement="=anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
  requirement="$requirement and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
  requirement="$requirement and certificate leaf[subject.OU] = \"$TEAM\""

  while IFS= read -r -d '' file; do
    part="${file#"$app/"}"
    for architecture in $ARCHITECTURES; do
      codesign --verify --strict --architecture "$architecture" -R "$requirement" "$file" 2>/dev/null \
        || fail "$part ($architecture) has no valid Developer ID signature of this team"
      details="$(codesign --display --verbose=4 --architecture "$architecture" "$file" 2>&1)" \
        || fail "Cannot read the signature of $part ($architecture)"
      grep -q -E '^CodeDirectory .*flags=0x[0-9a-f]+\(([a-z-]+,)*runtime(,[a-z-]+)*\)' <<<"$details" \
        || fail "The Hardened Runtime is off in $part ($architecture)"
      # A signature without a secure timestamp shows "Signed Time=" instead.
      grep -q '^Timestamp=' <<<"$details" || fail "No secure timestamp in $part ($architecture)"
      list="$(entitlements "$file" "$architecture")" || fail "Cannot read the entitlements of $part ($architecture)"
      case "$list" in
        *"<key>"*) fail "The entitlement list of $part ($architecture) is not empty" ;;
      esac
    done
  done < <(binaries "$app")
  echo "    Developer ID, same team: every binary"
  echo "    Hardened Runtime and secure timestamp: every binary"
  echo "    Entitlements of the helper tools: none"
}

check_notarized() {
  local app="$1" assessment
  xcrun stapler validate -q "$app" || fail "No valid notarization ticket attached"
  echo "    Notarization ticket: attached"
  # The answer contains the name in the certificate; it is not printed.
  assessment="$(spctl --assess --type execute --verbose=2 "$app" 2>&1)" || fail "Gatekeeper rejects the app"
  grep -q '^source=Notarized Developer ID$' <<<"$assessment" || fail "Gatekeeper does not see a notarized app"
  echo "    Gatekeeper: accepted, notarized"
}

# Prints one value of the app's Info.plist, nothing if it is not there.
info() { plutil -extract "$2" raw "$1/Contents/Info.plist" 2>/dev/null || true; }

# The updater's settings in a published app.
check_feed() {
  [ "$(info "$1" SUFeedURL)" = "$FEED_URL" ] || fail "The app does not have the update feed's address"
  [ -n "$PUBLIC_KEY" ] && [ "$(info "$1" SUPublicEDKey)" = "$PUBLIC_KEY" ] \
    || fail "The app does not have the public key for updates"
  [ "$(info "$1" SURequireSignedFeed)" = true ] && [ "$(info "$1" SURequireFeedBundleIdentifier)" = true ] \
    && [ "$(info "$1" SUVerifyUpdateBeforeExtraction)" = true ] || fail "The app would accept an unsigned feed or update"
  [ "$(info "$1" SUEnableAutomaticChecks)" = false ] || fail "Automatic update checks are not off by default"
  echo "    Updates: $FEED_URL, signed feed, automatic checks off"
}

# Everybody else's builds must not ask the maintainer's feed for updates.
check_no_feed() {
  [ -z "$(info "$1" SUFeedURL)$(info "$1" SUPublicEDKey)" ] || fail "A local build must not have an update feed"
  echo "    Updates: none, the app never goes online"
}

# The UUIDs of a binary or of debug symbols, one line for each processor type.
uuids() { dwarfdump --uuid "$1" | awk '{ print $2 }'; }

# A crash report can only be read with the symbols of exactly the build that
# crashed: every binary needs symbols with its UUID.
check_symbols() {
  local app="$1" symbols="$ARCHIVE/dSYMs" own file uuid known
  own="$symbols/Hueline.app.dSYM/Contents/Resources/DWARF/Hueline"
  [ -f "$own" ] || fail "The build has no debug symbols (dSYM)"
  # Symbols made from a stripped binary have the right UUID, but no source files.
  LC_ALL=C grep -a -q "HuelineApp.swift" "$own" || fail "The debug symbols are empty"
  known="$(find "$symbols" -path '*/DWARF/*' -type f -print0 | while IFS= read -r -d '' file; do uuids "$file"; done)"
  while IFS= read -r -d '' file; do
    for uuid in $(uuids "$file"); do
      grep -q -F -x "$uuid" <<<"$known" || fail "No debug symbols for ${file#"$app/"} ($uuid)"
    done
  done < <(binaries "$app")
  echo "    Debug symbols: complete, they belong to this build"
}

symbols_file() { echo "$SYMBOLS/Hueline-$1.dSYM.zip"; }

check_release() {
  check "$1"
  check_developer_id "$1"
  check_feed "$1"
  check_notarized "$1"
}

generate() {
  cd "$ROOT"
  echo "==> Generating Xcode project"
  xcodegen generate --quiet
}

# "generic" builds for every processor type, not only for this Mac's.
build() {
  xcodebuild \
    -project "$ROOT/Hueline.xcodeproj" \
    -scheme Hueline \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -derivedDataPath "$ROOT/build" \
    -packageCachePath "$ROOT/build/PackageCache" \
    -quiet \
    "$@"
}

build_local() {
  generate
  echo "==> Building (Release, $ARCHITECTURES), without an Apple account"
  build build
  check "$ROOT/build/Build/Products/Release/Hueline.app"
  check_no_feed "$ROOT/build/Build/Products/Release/Hueline.app"
  echo "==> Ready for this Mac, not for publishing: $ROOT/build/Build/Products/Release/Hueline.app"
}

# Signs Sparkle's helper tools, Sparkle and the app in the archive, from the
# inside out, in the order Sparkle documents. Xcode signs them again when it
# exports, but keeps their entitlements: Sparkle's Autoupdate comes with an
# application identifier that belongs to Sparkle and needs to go.
sign_archive() {
  local app="$ARCHIVE/Products/Applications/Hueline.app" part
  local sparkle="$app/Contents/Frameworks/Sparkle.framework"
  for part in \
    "$sparkle/Versions/B/XPCServices/Installer.xpc" \
    "$sparkle/Versions/B/XPCServices/Downloader.xpc" \
    "$sparkle/Versions/B/Autoupdate" \
    "$sparkle/Versions/B/Updater.app" \
    "$sparkle" \
    "$app"; do
    codesign --force --sign "$IDENTITY" --options runtime --timestamp "$part" 2>> "$OUT/sign.log" \
      || fail "Could not sign ${part##*/}, see $OUT/sign.log"
  done
}

# Exports the app with Xcode's Developer ID workflow. "manual" keeps Xcode from
# creating certificates or changing anything in the Apple account.
# $1: "export" (into a folder) or "upload" (to Apple), $2: folder
export_archive() {
  local options="$OUT/export-$1.plist"
  plutil -create xml1 "$options"
  plutil -insert method -string developer-id "$options"
  plutil -insert destination -string "$1" "$options"
  plutil -insert signingStyle -string manual "$options"
  plutil -insert signingCertificate -string "Developer ID Application" "$options"
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$options" \
    -exportPath "$2" > "$OUT/$1.log" 2>&1 || fail "Xcode could not $1 the app, see $OUT/$1.log"
}

# Asks once a minute for the notarized app. Says why it is still waiting, each
# time the reason changes. Xcode cannot read its Apple account while the Mac is
# locked, so that is no reason to stop.
wait_for_notarization() {
  local minute=0 reason last=""
  echo "==> Waiting for Apple (usually a few minutes; keep the Mac unlocked)"
  rm -rf "$OUT/notarized"
  until xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$OUT/notarized" \
    > "$OUT/notarized.log" 2>&1; do
    reason="$(sed -n -E 's/^error: ([^(]*).*/\1/p' "$OUT/notarized.log" | head -n 1)"
    case "$reason" in
      "No Accounts"*) reason="Xcode cannot read its Apple account. Is the Mac locked?" ;;
      "") reason="unknown reason, see $OUT/notarized.log" ;;
    esac
    [ "$reason" = "$last" ] || echo "    Not yet: $reason"
    last="$reason"
    minute=$((minute + 1))
    [ "$minute" -le "$NOTARIZATION_LIMIT" ] \
      || fail "No approval from Apple yet. Go on waiting with: $0 --continue ${OUT##*/}"
    sleep 60
  done
}

# Without the private key nobody could ever publish an update for the app. This
# also keeps a fork from shipping an app that asks the maintainer's feed.
check_update_key() {
  local key
  if [ ! -x "$KEY_TOOL" ]; then
    xcodebuild -resolvePackageDependencies -project "$ROOT/Hueline.xcodeproj" -scheme Hueline \
      -derivedDataPath "$ROOT/build" -packageCachePath "$ROOT/build/PackageCache" -quiet
  fi
  # -p prints the public key only.
  key="$("$KEY_TOOL" --account "$KEY_ACCOUNT" -p 2>/dev/null)" || key=""
  [ -n "$PUBLIC_KEY" ] && [ "$key" = "$PUBLIC_KEY" ] \
    || fail "The update signing key in the keychain does not belong to this script's public key, see docs/releasing.md"
}

# Leaves the signed and checked app in $OUT/signed.
build_signed() {
  read_team
  # The certificate's hash, not its name: the name is the same after a renewal.
  # security lists them in no useful order, so more than one is an error.
  IDENTITY="$(security find-identity -v -p codesigning \
    | sed -n -E "s/^ *[0-9]+\) ([0-9A-F]{40}) \"Developer ID Application: .*\($TEAM\)\"$/\1/p" | sort -u)"
  [ -n "$IDENTITY" ] \
    || fail "No valid Developer ID Application certificate of this team in the keychain"
  [ "${#IDENTITY}" -eq 40 ] || fail "More than one Developer ID Application certificate in the keychain, see docs/releasing.md"
  generate
  check_update_key
  rm -rf "$OUT"
  mkdir -p "$OUT"
  cp "$ROOT/Hueline/Resources/Info.plist" "$OUT/Info.plist"
  plutil -insert SUFeedURL -string "$FEED_URL" "$OUT/Info.plist"
  plutil -insert SUPublicEDKey -string "$PUBLIC_KEY" "$OUT/Info.plist"

  echo "==> Building and signing (Release, $ARCHITECTURES)"
  build -archivePath "$ARCHIVE" -xcconfig "$SIGNING" \
    INFOPLIST_FILE="$OUT/Info.plist" \
    ${VERSION_SETTINGS[@]+"${VERSION_SETTINGS[@]}"} \
    CODE_SIGN_IDENTITY="Developer ID Application" \
    ENABLE_HARDENED_RUNTIME=YES \
    OTHER_CODE_SIGN_FLAGS=--timestamp \
    archive
  sign_archive
  export_archive export "$OUT/signed"
  check "$OUT/signed/Hueline.app"
  check_developer_id "$OUT/signed/Hueline.app"
  check_feed "$OUT/signed/Hueline.app"
  check_symbols "$OUT/signed/Hueline.app"
}

build_release() {
  # A finished zip may already be published, and Apple's approval belongs to it.
  [ -z "$(find "$OUT" -maxdepth 1 -name 'Hueline-*.zip' 2>/dev/null)" ] \
    || fail "There is already a finished zip in $OUT. Move it away to build this version again."
  [ ! -e "$(symbols_file "${OUT##*/}")" ] \
    || fail "This version was already finished: $(symbols_file "${OUT##*/}") exists. Move it away to build it again."
  build_signed
  [ "$(info "$OUT/signed/Hueline.app" CFBundleShortVersionString)" = "${OUT##*/}" ] \
    || fail "The app does not have the version ${OUT##*/}"
  rm -rf "$OUT/signed"

  echo "==> Uploading to Apple for notarization"
  export_archive upload "$OUT/upload"
  finish_release
}

# Everything after the upload.
finish_release() {
  local version zip
  wait_for_notarization

  version="$(plutil -extract CFBundleShortVersionString raw "$OUT/notarized/Hueline.app/Contents/Info.plist")"
  zip="$OUT/Hueline-$version.zip"
  rm -f "$zip"
  ditto -c -k --sequesterRsrc --keepParent "$OUT/notarized/Hueline.app" "$zip"
  rm -rf "$OUT/notarized"

  # Check what users will unpack, not the app the zip was made from.
  rm -rf "$OUT/unpacked"
  mkdir "$OUT/unpacked"
  ditto -x -k "$zip" "$OUT/unpacked"
  check_release "$OUT/unpacked/Hueline.app"
  check_symbols "$OUT/unpacked/Hueline.app"
  rm -rf "$OUT/unpacked"
  mkdir -p "$SYMBOLS"
  ditto -c -k --keepParent "$ARCHIVE/dSYMs" "$(symbols_file "$version")"

  echo "==> Ready to publish: $zip"
  echo "    SHA-256: $(shasum -a 256 "$zip" | cut -d ' ' -f 1)"
  echo "    Debug symbols, never publish them: $(symbols_file "$version")"
  echo "    Next: scripts/prepare-update.sh, see docs/releasing.md"
}

case "${1:-}" in
  "")
    use_version
    build_release
    ;;
  --trial)
    [ $# -eq 3 ] && [[ "$3" =~ ^[1-9][0-9]*$ ]] || usage
    use_version "$2"
    VERSION_SETTINGS=(MARKETING_VERSION="$2" CURRENT_PROJECT_VERSION="$3")
    build_release
    echo "    Only for trying an update. Never publish it."
    ;;
  --continue)
    [ $# -le 2 ] || usage
    use_version "${2:-}"
    grep -q "EXPORT SUCCEEDED" "$OUT/upload.log" 2>/dev/null || fail "Nothing was uploaded yet"
    read_team
    finish_release
    ;;
  --signed)
    [ $# -eq 1 ] || usage
    # Its own folder, so that a finished zip in build/release stays.
    OUT="$ROOT/build/signed"
    ARCHIVE="$OUT/Hueline.xcarchive"
    build_signed
    echo "==> Ready for this Mac, not for publishing: $OUT/signed/Hueline.app"
    ;;
  --local)
    [ $# -eq 1 ] || usage
    build_local
    ;;
  --check)
    [ $# -eq 2 ] || usage
    check "$2"
    ;;
  --check-release)
    [ $# -eq 2 ] || usage
    read_team
    check_release "$2"
    ;;
  *) usage ;;
esac
