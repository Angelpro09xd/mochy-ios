#!/bin/bash
# Build an unsigned IPA on a Mac (Xcode 15+ and Homebrew needed).
set -euo pipefail
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
xcodebuild -project MochyiOS.xcodeproj -scheme MochyiOS -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
rm -rf Payload Mochy-iOS-unsigned.ipa
mkdir Payload
cp -R build/Build/Products/Release-iphoneos/MochyiOS.app Payload/
zip -qry Mochy-iOS-unsigned.ipa Payload
echo "Listo: $(pwd)/Mochy-iOS-unsigned.ipa"
