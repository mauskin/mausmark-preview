#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

out="$PWD/build/distribution"
mkdir -p "$out"
stage=$(mktemp -d "$out/.stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT

xcodebuild -quiet -project MausmarkPreview.xcodeproj -scheme Mausmark \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$stage/derived" 'ARCHS=arm64 x86_64' \
    ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO build

app="$stage/Mausmark.app"
mv "$stage/derived/Build/Products/Release/Mausmark.app" "$app"
extension="$app/Contents/PlugIns/MausmarkPreviewExtension.appex"
notices="$app/Contents/Resources/Licenses"
mkdir -p "$notices/MausmarkBridge"
cp LICENSE "$notices/"
vendor=Vendor/MausmarkBridge.xcframework
cp "$vendor/LICENSE" "$vendor/HTML-LICENSE.txt" "$vendor/UNICODE-LICENSE.txt" "$notices/MausmarkBridge/"
codesign --force --sign - --entitlements PreviewExtension/Preview.entitlements "$extension"
codesign --force --sign - --entitlements App/App.entitlements "$app"

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
zip="Mausmark-$version-macOS.zip"
ditto -c -k --keepParent "$app" "$stage/$zip"
ditto -x -k "$stage/$zip" "$stage/check"
checked="$stage/check/Mausmark.app"
codesign --verify --deep --strict --all-architectures "$checked"
for executable in "$checked/Contents/MacOS/Mausmark" \
    "$checked/Contents/PlugIns/MausmarkPreviewExtension.appex/Contents/MacOS/MausmarkPreviewExtension"; do
    architectures=$(lipo -archs "$executable")
    for arch in arm64 x86_64; do
        case " $architectures " in
            *" $arch "*) ;;
            *) echo "Missing $arch in $executable" >&2; exit 1 ;;
        esac
    done
done
mv "$stage/$zip" "$out/$zip"
shasum -a 256 "$out/$zip"
