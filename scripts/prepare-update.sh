#!/usr/bin/env bash
# Prepares the update feed (appcast) for a finished zip in ./build/update: one
# signed entry with the version, build number, lowest macOS, size, signature,
# release notes and the zip's address on GitHub Releases.
#
# Publishes nothing. The order matters: first the zip on GitHub Releases, then
# --check-download, and only then the feed. See docs/releasing.md.
#
# Needs the update signing key in the keychain (account "hueline"); macOS may
# ask for the login password. The key is never printed or written to a file.
#
# Usage: scripts/prepare-update.sh <zip> <release notes.md>
#        scripts/prepare-update.sh --check-download  after the zip is published:
#                                     can everyone download exactly this zip?
#        scripts/prepare-update.sh --empty   a signed feed without any version
#        scripts/prepare-update.sh --trial <zip> <release notes.md>  the same for a
#                                     server on this Mac, in ./build/update-trial;
#                                     never publish it
#        scripts/prepare-update.sh --test <zip> <notes.md> <address> <folder>
#                                     only for scripts/build-update-test.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/build/SourcePackages/artifacts/sparkle/Sparkle/bin"
OUT="$ROOT/build/update"
ACCOUNT="hueline"
FEED_URL="https://hueline.github.io/appcast.xml"
DOWNLOADS="https://github.com/hueline/hueline/releases/download"
BUNDLE_ID="io.github.hueline.Hueline"
# release, trial (real app and key, local address) or test (test app and key)
MODE="release"
LOCAL="http://localhost:8017"
WORK=""
trap '[ -z "$WORK" ] || rm -rf "$WORK"' EXIT

fail() { echo "ERROR: $*" >&2; exit 1; }

usage() { fail "Usage: $0 <zip> <release notes.md> | --trial <zip> <release notes.md> | --check-download | --empty"; }

# A value of a feed, by XPath; nothing if it is not there.
value() { xmllint --nonet --xpath "string($2)" "$1" 2>/dev/null || true; }

# Writes and signs a feed. $1: file, $2: title, $3: bundle ID, $4: entry or ""
write_feed() {
  cat > "$1" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>$2</title>
    <sparkle:bundleIdentifier>$3</sparkle:bundleIdentifier>
$4  </channel>
</rss>
XML
  xmllint --nonet --noout "$1" || fail "The feed is not valid XML"
  "$BIN/sign_update" --account "$ACCOUNT" "$1" > /dev/null || fail "Could not sign the feed"
  "$BIN/sign_update" --account "$ACCOUNT" --verify "$1" || fail "The feed's signature is not valid"
}

# The build number of the published feed's newest entry, 0 for an empty feed.
published_build() {
  local feed="$WORK/published.xml" build
  curl --disable --fail --silent --show-error --max-time 30 --output "$feed" "$FEED_URL" \
    || fail "Cannot read the published feed at $FEED_URL"
  "$BIN/sign_update" --account "$ACCOUNT" --verify "$feed" > /dev/null \
    || fail "The published feed is not signed with this key"
  build="$(value "$feed" '//item[1]/*[local-name()="version"]')"
  echo "${build:-0}"
}

# $1: zip, $2: release notes, $3: address of the folder the zip will be in; for
# a release it comes from the version
prepare() {
  local zip="$1" notes="$2" address="${3:-}" app plist name version build system id signature published entry
  [ -f "$zip" ] || fail "No zip at $zip"
  [ -s "$notes" ] || fail "No release notes at $notes"
  ! grep -q ']]>' "$notes" || fail "The release notes must not contain ]]>"

  # What users will unpack is what the feed describes.
  mkdir "$WORK/app"
  ditto -x -k "$zip" "$WORK/app"
  app="$(find "$WORK/app" -maxdepth 1 -name '*.app')"
  [ -d "$app" ] || fail "The zip must contain exactly one app"
  if [ "$MODE" = test ]; then
    "$ROOT/scripts/build-release.sh" --check "$app"
  else
    "$ROOT/scripts/build-release.sh" --check-release "$app"
  fi

  plist="$app/Contents/Info.plist"
  name="$(plutil -extract CFBundleDisplayName raw "$plist")"
  version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
  build="$(plutil -extract CFBundleVersion raw "$plist")"
  system="$(plutil -extract LSMinimumSystemVersion raw "$plist")"
  id="$(plutil -extract CFBundleIdentifier raw "$plist")"
  [[ "$build" =~ ^[1-9][0-9]*$ ]] || fail "The build number must be a whole number, not $build"
  [ "$(plutil -extract SUPublicEDKey raw "$plist")" = "$("$BIN/generate_keys" --account "$ACCOUNT" -p)" ] \
    || fail "The app's public key does not belong to the key in the keychain"

  if [ "$MODE" = test ]; then
    [ "$id" != "$BUNDLE_ID" ] || fail "--test is not for the real app"
  else
    [ "$id" = "$BUNDLE_ID" ] || fail "Unexpected bundle ID $id"
    [ "$(basename "$zip")" = "Hueline-$version.zip" ] || fail "The zip must be called Hueline-$version.zip"
  fi
  if [ "$MODE" = release ]; then
    # Sparkle compares build numbers, not versions.
    published="$(published_build)"
    [ "$build" -gt "$published" ] || fail "Build number $build is not higher than the published $published"
    address="$DOWNLOADS/v$version"
  fi

  signature="$("$BIN/sign_update" --account "$ACCOUNT" "$zip")" || fail "Could not sign the zip"
  entry="    <item>
      <title>Version $version</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$system</sparkle:minimumSystemVersion>
      <description sparkle:format=\"markdown\"><![CDATA[$(cat "$notes")]]></description>
      <enclosure url=\"$address/$(basename "$zip")\" $signature type=\"application/octet-stream\" />
    </item>
"
  write_feed "$OUT/appcast.xml" "$name" "$id" "$entry"

  echo "==> Ready, nothing is published: $OUT/appcast.xml"
  echo "    Version $version, build $build, macOS $system or later"
  echo "    Zip: $zip"
  echo "    Address: $address/$(basename "$zip")"
  echo "    SHA-256: $(shasum -a 256 "$zip" | cut -d ' ' -f 1)"
}

# Downloads the zip like a stranger, without any GitHub account.
check_download() {
  local feed="$OUT/appcast.xml" url signature length
  [ -f "$feed" ] || fail "No feed prepared yet"
  "$BIN/sign_update" --account "$ACCOUNT" --verify "$feed" || fail "The feed's signature is not valid"
  url="$(value "$feed" '//item[1]/enclosure/@url')"
  length="$(value "$feed" '//item[1]/enclosure/@length')"
  signature="$(value "$feed" '//item[1]/enclosure/@*[local-name()="edSignature"]')"
  [ -n "$url" ] || fail "The prepared feed has no version"
  echo "==> Downloading $url"
  curl --disable --fail --silent --show-error --location --max-time 120 --output "$WORK/download.zip" "$url" \
    || fail "Not everyone can download the zip yet. Do not publish the feed."
  [ "$(stat -f %z "$WORK/download.zip")" = "$length" ] \
    && "$BIN/sign_update" --account "$ACCOUNT" --verify "$WORK/download.zip" "$signature" \
    || fail "The published zip is not the one in the feed. Do not publish the feed."
  echo "==> The zip is published and the right one. The feed can follow: $feed"
}

[ -x "$BIN/sign_update" ] || fail "Build Hueline once first, it downloads the signing tools"
WORK="$(mktemp -d "$ROOT/build/prepare-update.XXXXXX")"

case "${1:-}" in
  --test)
    [ $# -eq 5 ] || usage
    MODE="test"
    ACCOUNT="hueline-test"
    OUT="$5"
    prepare "$2" "$3" "$4"
    ;;
  --trial)
    [ $# -eq 3 ] || usage
    MODE="trial"
    OUT="$ROOT/build/update-trial"
    mkdir -p "$OUT"
    prepare "$2" "$3" "$LOCAL"
    cp "$2" "$OUT/"
    echo "    Only for a server on this Mac. Never publish it."
    ;;
  --empty)
    [ $# -eq 1 ] || usage
    mkdir -p "$OUT"
    write_feed "$OUT/appcast.xml" "Hueline" "$BUNDLE_ID" ""
    echo "==> Ready, nothing is published: $OUT/appcast.xml (no version)"
    ;;
  --check-download)
    [ $# -eq 1 ] || usage
    check_download
    ;;
  ""|-*) usage ;;
  *)
    [ $# -eq 2 ] || usage
    mkdir -p "$OUT"
    prepare "$1" "$2"
    ;;
esac
