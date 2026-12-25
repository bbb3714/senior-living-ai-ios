#!/usr/bin/env bash
set -euo pipefail
xcodebuild -version
sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
major="${sdk%%.*}"
[[ "$major" =~ ^[0-9]+$ ]] && (( major >= 26 )) || {
  echo "The runner needs Xcode with iOS SDK 26 or later." >&2
  exit 1
}
echo "iOS SDK $sdk"
