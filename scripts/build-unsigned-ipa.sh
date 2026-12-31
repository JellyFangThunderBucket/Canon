#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
output_dir="$PWD/build"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT

xcodebuild \
    -project Canon.xcodeproj -scheme Kanon -configuration Release \
    -sdk iphoneos -destination 'generic/platform=iOS' \
    -derivedDataPath "$output_dir/DerivedData" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
    build

app="$output_dir/DerivedData/Build/Products/Release-iphoneos/Canon.app"
test -x "$app/Canon"
test ! -e "$app/_CodeSignature"
xcrun lipo "$app/Canon" -verify_arch arm64
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Info.plist")"
ipa="$output_dir/Kanon-$version-unsigned.ipa"

mkdir "$staging/Payload"
ditto "$app" "$staging/Payload/Canon.app"
(cd "$staging" && /usr/bin/zip -qry -0 Canon.ipa Payload)
/usr/bin/unzip -tq "$staging/Canon.ipa"
/usr/bin/unzip -p "$staging/Canon.ipa" Payload/Canon.app/Info.plist | /usr/bin/plutil -lint -
mv -f "$staging/Canon.ipa" "$ipa"
printf 'Unsigned IPA: %s\n' "$ipa"
