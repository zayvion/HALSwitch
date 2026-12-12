#!/bin/sh
# Build a local universal DMG. No upload, Apple account or installed service is involved.
set -eu
if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != "--sign-update" ]; }; then
    echo "Usage: Scripts/Package.sh [--sign-update]" >&2
    exit 1
fi
cd "$(dirname "$0")/.."
root="$PWD/.build/Distribution"
# Do not reuse local build outputs when preparing artifacts for other users.
if [ "${1:-}" = "--sign-update" ]; then
    root="$root/Signed"
fi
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
updater="$app/Contents/Helpers/HALSwitchUpdater.app/Contents"
for binary in "$app/Contents/MacOS/HALSwitch" "$worker" \
    "$updater/MacOS/HALSwitchUpdater" "$updater/Frameworks/Sparkle.framework/Sparkle"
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
grep -Fq "${actual%% *}" "$seal" || {
    echo "Embedded HALSwitchHelper does not match the signed build. Rebuild from clean products." >&2
    exit 1
}

# Keep Finder metadata generation isolated from the application and system Python.
tools="$PWD/.build/dmg-env"
if [ ! -x "$tools/bin/dmgbuild" ]; then
    python3 -m venv "$tools"
    "$tools/bin/python" -m pip install dmgbuild==2.0.0
fi
swift Scripts/DrawInstaller.swift "$root"
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
output="$PWD/dist"
# Keep a failed signing run from pairing an earlier appcast with a new image.
staging=$(mktemp -d "$root/Package.XXXXXX")
image="$staging/HALSwitch-$version-universal.dmg"
"$tools/bin/dmgbuild" -s Scripts/Installer.py \
    -D "app=$app" -D "background=$root/Install.png" HALSwitch "$image"
/usr/bin/hdiutil verify -quiet "$image"
if [ "${1:-}" = "--sign-update" ]; then
    output="$output/v$version"
    /bin/sh Scripts/SignUpdate.sh "$app" "$image" "$root/Xcode/SourcePackages/artifacts/sparkle/Sparkle/bin"
fi
mkdir -p "$output"
cd "$staging"
/usr/bin/shasum -a 256 "$(basename "$image")" > "$image.sha256"
mv "$image" "$image.sha256" "$output/"
if [ -f appcast.xml ]; then
    mv appcast.xml "$output/"
fi
cd "$output"
rmdir "$staging"
printf 'Verified %s/%s\n' "$output" "$(basename "$image")"
