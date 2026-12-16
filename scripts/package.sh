#!/bin/bash
# Build an ad-hoc signed universal ZIP from a clean checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist build
work="$(mktemp -d "$PWD/build/package.XXXXXX")"
xcodebuild -quiet -project NextUp.xcodeproj -scheme NextUp -configuration Release \
    -derivedDataPath "$work/DerivedData" -destination 'generic/platform=macOS' \
    ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
    DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=all build
app="$work/DerivedData/Build/Products/Release/NextUp.app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
file="NextUp-$version-macOS-universal.zip"
architectures="$(lipo -archs "$app/Contents/MacOS/NextUp")"
for target in arm64 x86_64; do
    if [[ " $architectures " != *" $target "* ]]; then
        echo "Missing $target in $architectures" >&2
        exit 1
    fi
done
if LC_ALL=C grep -aFq "$HOME/" "$app/Contents/MacOS/NextUp"; then
    echo "Local build paths found in executable" >&2
    exit 1
fi
codesign --verify --deep --strict "$app"
mkdir "$work/archive"
ditto --noextattr --noqtn "$app" "$work/archive/NextUp.app"
cp LICENSE "$work/archive/"
ditto -c -k --norsrc --noextattr --noqtn "$work/archive" "$work/$file"
ditto -x -k "$work/$file" "$work/unpacked"
codesign --verify --deep --strict "$work/unpacked/NextUp.app"
mv "$work/$file" dist/
(cd dist && shasum -a 256 "$file" > "$file.sha256" && shasum -a 256 -c "$file.sha256")
