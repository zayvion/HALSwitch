#!/bin/sh
# Build a local universal DMG. No upload, Apple account or installed service is involved.
set -eu
cd "$(dirname "$0")/.."
root="$PWD/.build/Distribution"
mkdir -p "$root"
xcodebuild -project HALSwitch.xcodeproj -scheme HALSwitch -configuration Release \
    -derivedDataPath "$root/Xcode" -destination 'generic/platform=macOS' \
    ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build

app="$root/Xcode/Build/Products/Release/HALSwitch.app"
seal="$root/Xcode/Build/Intermediates.noindex/HALSwitch.build/Release/HALSwitch.build/DerivedSources/HelperSeal.swift"
worker="$app/Contents/MacOS/HALSwitchHelper"

# Verify the final embedded executable, since stripping or re-signing it would
# invalidate the digest checked at authorization time.
/usr/bin/codesign --verify --deep --strict --all-architectures "$app"
for binary in "$app/Contents/MacOS/HALSwitch" "$worker"
do
    slices=$(/usr/bin/lipo -archs "$binary")
    for architecture in x86_64 arm64
    do
        echo "$slices" | grep -qw "$architecture"
    done
done
test -f "$app/Contents/Resources/AppIcon.icns"
test ! -e "$app/Contents/Library/LaunchDaemons/cn.lzllzl.HALSwitch.Helper.plist"
actual=$(/usr/bin/openssl dgst -sha256 -r "$worker")
grep -Fq "${actual%% *}" "$seal"

# Use a fresh payload folder to avoid packaging previous builds or project files.
stage=$(/usr/bin/mktemp -d "$root/Payload.XXXXXXXX")
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
output="$PWD/dist"
mkdir -p "$output"
image="$output/HALSwitch-$version-universal.dmg"
/usr/bin/ditto "$app" "$stage/HALSwitch.app"
ln -s /Applications "$stage/Applications"
/usr/bin/hdiutil create -quiet -ov -fs HFS+ -volname HALSwitch -format UDZO -srcfolder "$stage" "$image"
/usr/bin/hdiutil verify -quiet "$image"
cd "$output"
/usr/bin/shasum -a 256 "$(basename "$image")" > "$image.sha256"
printf 'Verified %s\n' "$image"
