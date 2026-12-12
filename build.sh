#!/bin/sh
set -eu
cd "$(dirname "$0")"

cmd=${1:-test}
usage='usage: ./build.sh [test|install|release]'
[ "$#" -le 1 ] || { echo "$usage" >&2; exit 2; }
case "$cmd" in
    help|--help) echo "$usage"; exit 0 ;;
    test) exec xcodebuild -quiet -scheme Mausmark -derivedDataPath build -configuration Debug \
        -destination "platform=macOS,arch=$(uname -m)" test ;;
    install)
        dest="$HOME/Applications/Mausmark.app"
        if [ -e /Applications/Mausmark.app ]; then
            if [ -e "$dest" ]; then
                echo "Mausmark.app exists in both ~/Applications and /Applications. Remove one copy and retry." >&2
                exit 1
            fi
            dest=/Applications/Mausmark.app
        fi
        ;;
    release) ;;
    *) echo "$usage" >&2; exit 2 ;;
esac

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
xcodebuild -quiet -scheme Mausmark -configuration Release -derivedDataPath "$stage" \
    -destination 'generic/platform=macOS' 'ARCHS=arm64 x86_64' build
app="$stage/Build/Products/Release/Mausmark.app"
codesign --verify --deep --strict --all-architectures "$app"

if [ "$cmd" = install ]; then
    mkdir -p "$(dirname "$dest")"
    if [ -e "$dest" ]; then
        id=$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")
        [ "$id" = eu.myshkin.mausmark.preview ] || { echo "Unexpected app at $dest" >&2; exit 1; }
        mv "$dest" "$stage/previous.app"
    fi
    if ! mv "$app" "$dest"; then
        if [ -d "$stage/previous.app" ]; then mv "$stage/previous.app" "$dest"; fi
        exit 1
    fi
    open "$dest"
    if [ -d "$stage/previous.app" ]; then qlmanage -r; fi
    exit 0
fi

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
zip="Mausmark-$version-macOS.zip"
ditto -c -k --keepParent "$app" "$stage/$zip"
ditto -x -k "$stage/$zip" "$stage/check"
checked="$stage/check/Mausmark.app"
codesign --verify --deep --strict --all-architectures "$checked"
for arch in arm64 x86_64; do
    lipo "$checked/Contents/MacOS/Mausmark" -verify_arch "$arch"
    lipo "$checked/Contents/PlugIns/MausmarkPreviewExtension.appex/Contents/MacOS/MausmarkPreviewExtension" -verify_arch "$arch"
done
mkdir -p build/distribution
mv "$stage/$zip" build/distribution/
shasum -a 256 "build/distribution/$zip"
