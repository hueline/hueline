#!/usr/bin/env bash
# Builds the update test: an old (0.0.1) and a new (0.0.2) "Hueline Update Test"
# from the same code, and a signed feed for them, into ./build/sparkle-test.
#
# The test feed address, the test key and the exception for a local server are
# only in a copy of Info.plist in ./build; normal builds never contain them.
# Needs the test key in the keychain (account "hueline-test"), see
# "Test an update" in docs/releasing.md. Nothing is installed or started.
#
# "self-check" builds a second set with its own bundle ID into
# ./build/sparkle-self-check, for trying things out before the real test.
# Usage: scripts/build-update-test.sh [self-check]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
case "${1:-}" in
  "") BUNDLE_ID="io.github.hueline.HuelineUpdateTest"; OUT="$ROOT/build/sparkle-test" ;;
  self-check) BUNDLE_ID="io.github.hueline.HuelineUpdateSelfCheck"; OUT="$ROOT/build/sparkle-self-check" ;;
  *) echo "Usage: $0 [self-check]" >&2; exit 1 ;;
esac
ACCOUNT="hueline-test"
FEED="http://localhost:8017"
NAME="Hueline Update Test"
BIN="$ROOT/build/SourcePackages/artifacts/sparkle/Sparkle/bin"

cd "$ROOT"
xcodegen generate --quiet
[ -x "$BIN/generate_keys" ] || { echo "ERROR: Build Hueline once first, it downloads the signing tools" >&2; exit 1; }
PUBLIC_KEY="$("$BIN/generate_keys" --account "$ACCOUNT" -p)" || {
  echo "ERROR: No test key \"$ACCOUNT\" in the keychain, see docs/releasing.md" >&2
  exit 1
}
mkdir -p "$OUT/www"

PLIST="$OUT/Info.plist"
cp Hueline/Resources/Info.plist "$PLIST"
plutil -replace CFBundleDisplayName -string "$NAME" "$PLIST"
plutil -replace SUFeedURL -string "$FEED/appcast.xml" "$PLIST"
plutil -replace SUPublicEDKey -string "$PUBLIC_KEY" "$PLIST"
plutil -replace NSAppTransportSecurity -json '{"NSAllowsLocalNetworking": true}' "$PLIST"

build() {
  local version="${1:?}" number="${2:?}" folder="${3:?}"
  local zip="$OUT/www/HuelineUpdateTest-$version.zip"
  echo "==> Building $NAME $version ($number)"
  # For both processor types, as in a published build.
  xcodebuild -project "$ROOT/Hueline.xcodeproj" -scheme Hueline -configuration Release \
    -destination "generic/platform=macOS" \
    -derivedDataPath "$ROOT/build" -packageCachePath "$ROOT/build/PackageCache" \
    SYMROOT="$OUT/products" OBJROOT="$OUT/objects" \
    INFOPLIST_FILE="$PLIST" PRODUCT_NAME="$NAME" \
    PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$number" -quiet build
  rm -rf "${OUT:?}/${folder:?}"
  mkdir -p "$OUT/$folder"
  ditto "$OUT/products/Release/$NAME.app" "$OUT/$folder/$NAME.app"
  "$ROOT/scripts/build-release.sh" --check "$OUT/$folder/$NAME.app"
  ditto -c -k --sequesterRsrc --keepParent "$OUT/$folder/$NAME.app" "$zip"
  # Only the zip stays: a second copy with the same bundle ID could confuse
  # macOS about which app to open at login.
  rm -rf "${OUT:?}/${folder:?}" "${OUT:?}/products"
}

build 0.0.1 1 old
build 0.0.2 2 new

echo "==> Signing the update and the feed"
SIGNATURE="$("$BIN/sign_update" --account "$ACCOUNT" "$OUT/www/HuelineUpdateTest-0.0.2.zip")"
cat > "$OUT/www/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>$NAME</title>
    <item>
      <title>Version 0.0.2</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>2</sparkle:version>
      <sparkle:shortVersionString>0.0.2</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <description sparkle:format="plain-text"><![CDATA[Test update. Nothing is new except the version number.]]></description>
      <enclosure url="$FEED/HuelineUpdateTest-0.0.2.zip" $SIGNATURE type="application/octet-stream" />
    </item>
  </channel>
</rss>
XML
"$BIN/sign_update" --account "$ACCOUNT" "$OUT/www/appcast.xml"
"$BIN/sign_update" --account "$ACCOUNT" --verify "$OUT/www/appcast.xml"

cat > "$OUT/www/index.html" <<HTML
<!DOCTYPE html><html lang="en"><meta charset="utf-8"><title>$NAME</title>
<p><a href="HuelineUpdateTest-0.0.1.zip">Download $NAME 0.0.1</a></p></html>
HTML
echo "==> Ready: $OUT"
