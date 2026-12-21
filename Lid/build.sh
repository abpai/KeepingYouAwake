#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# The standard scheme has no Sparkle updater. Preserve the app's sandbox entitlements.
xcodebuild -workspace KeepingYouAwake.xcworkspace -scheme KeepingYouAwake \
    -configuration Release -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath build/DerivedData CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual \
    DEVELOPMENT_TEAM= OTHER_CODE_SIGN_FLAGS= ONLY_ACTIVE_ARCH=YES build

out=build/Lid
app="$out/KeepingYouAwake Lid.app"
mkdir -p "$out"
rsync -a --delete build/DerivedData/Build/Products/Release/KeepingYouAwake.app/ "$app/"
codesign --verify --strict --deep -R='identifier "com.abpai.KeepingYouAwake"' "$app"

xcrun clang -fobjc-arc -fblocks -O2 -mmacosx-version-min=12.0 Lid/helper.m \
    -framework Foundation -framework IOKit -o "$out/LidHelper"
codesign --force --sign - --options runtime --identifier com.abpai.KeepingYouAwake.lid "$out/LidHelper"
cp Lid/Install.command "$out/"
echo "Run $out/Install.command to authorize this build for closed-lid sessions."
