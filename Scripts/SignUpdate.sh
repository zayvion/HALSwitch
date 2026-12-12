#!/bin/sh
# Invoked only by Package.sh --sign-update, after verification of the app and final image.
set -eu
app=$1
image=$2
tools=$3
info="$app/Contents/Info.plist"
account=cn.lzllzl.HALSwitch

# Read only the public key. Sparkle keeps the private key in the maintainer's login keychain.
public=$("$tools/generate_keys" --account "$account" -p)
test -n "$public"
test "$public" = "$(/usr/bin/plutil -extract SUPublicEDKey raw "$info")" || {
    echo "The signing key does not match this build. No appcast produced." >&2
    exit 1
}
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$info")
build=$(/usr/bin/plutil -extract CFBundleVersion raw "$info")
minimum=$(/usr/bin/plutil -extract LSMinimumSystemVersion raw "$info")
owner=$(/usr/bin/plutil -extract GITHUB_OWNER raw "$info")
repo=$(/usr/bin/plutil -extract GITHUB_REPO raw "$info")
printf '%s\n' "$version" | grep -Eq '^[0-9]+[.][0-9]+[.][0-9]+$'
printf '%s\n' "$build" | grep -Eq '^[0-9]+$'
printf '%s\n' "$minimum" | grep -Eq '^[0-9]+([.][0-9]+){1,2}$'
printf '%s\n' "$owner/$repo" | grep -Eq '^[a-zA-Z0-9_-]+/[a-zA-Z0-9_-]+$'
test "$(basename "$image")" = "HALSwitch-$version-universal.dmg"
url="https://github.com/$owner/$repo/releases/download/v$version/$(basename "$image")"
length=$(/usr/bin/stat -f '%z' "$image")
signature=$("$tools/sign_update" --account "$account" -p "$image")
"$tools/sign_update" --account "$account" --verify "$image" "$signature"

# Only publish the feed after both signatures have been checked. Never edit its bytes afterwards.
directory=$(dirname "$image")
cat > "$directory/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>HALSwitch</title>
        <item>
            <title>HALSwitch $version</title>
            <sparkle:version>$build</sparkle:version>
            <sparkle:shortVersionString>$version</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
            <enclosure url="$url" length="$length" type="application/octet-stream" sparkle:edSignature="$signature"/>
        </item>
    </channel>
</rss>
XML
"$tools/sign_update" --account "$account" "$directory/appcast.xml"
"$tools/sign_update" --account "$account" --verify "$directory/appcast.xml"
printf 'Verified signed feed for v%s\n' "$version"
