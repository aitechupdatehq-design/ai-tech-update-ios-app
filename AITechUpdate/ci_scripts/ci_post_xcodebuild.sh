#!/bin/sh
# Xcode Cloud post-build script.
# Only the "TV Screenshots" workflow does anything here: it captures the TV
# app's home screen from the simulator build and uploads it to App Store
# Connect via the repo's fastlane lane. Every other workflow exits at once.
set -e

if [ "$CI_WORKFLOW" != "TV Screenshots" ]; then
  echo "ci_post_xcodebuild: workflow '$CI_WORKFLOW' — nothing to do."
  exit 0
fi

echo "ci_post_xcodebuild: TV Screenshots capture starting."

# App Store Connect API key, supplied as secret workflow environment
# variables: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8_BASE64 (base64 of the .p8).
mkdir -p ~/private_keys
echo "$ASC_KEY_P8_BASE64" | base64 --decode > ~/private_keys/AuthKey_${ASC_KEY_ID}.p8
export ASC_KEY_ID ASC_ISSUER_ID

cd "$CI_PRIMARY_REPOSITORY_PATH"

APP_PATH=$(find "$CI_DERIVED_DATA_PATH/Build/Products" -name "AITechUpdateTV.app" | head -1)
echo "TV app: $APP_PATH"

UDID=$(xcrun simctl list devices available | grep "Apple TV 4K" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/')
if [ -z "$UDID" ]; then
  RUNTIME=$(xcrun simctl list runtimes | grep "tvOS" | tail -1 | awk '{print $NF}')
  DEVTYPE=$(xcrun simctl list devicetypes | grep "Apple TV 4K" | head -1 | sed -E 's/.*\(([^)]+)\).*/\1/')
  UDID=$(xcrun simctl create "Apple TV 4K" "$DEVTYPE" "$RUNTIME")
fi
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b

xcrun simctl install "$UDID" "$APP_PATH"
xcrun simctl launch "$UDID" com.aitechupdate.app || true
sleep 10
xcrun simctl launch "$UDID" com.aitechupdate.app || true
sleep 5

mkdir -p fastlane/screenshots-tv/en-CA
xcrun simctl io "$UDID" screenshot fastlane/screenshots-tv/en-CA/01-home.png

bundle install --jobs 4 --retry 3
bundle exec fastlane shots_tv

echo "ci_post_xcodebuild: TV screenshot uploaded."
