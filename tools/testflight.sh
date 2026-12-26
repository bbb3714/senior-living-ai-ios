#!/usr/bin/env bash
# Run ONLY on an ephemeral GitHub-hosted macOS runner. Signing secrets are
# provided by the repository owner through GitHub Actions secrets.
set -euo pipefail
umask 077
[[ "${GITHUB_ACTIONS:-}" == "true" && "${RUNNER_OS:-}" == "macOS" && "${GITHUB_REF:-}" == "refs/heads/main" ]] || {
  echo "This signing script is restricted to the approved macOS main-branch workflow." >&2; exit 1;
}
for name in APPLE_TEAM_ID APPLE_CERTIFICATE_P12_BASE64 APPLE_CERTIFICATE_PASSWORD APPLE_PROFILE_BASE64 APP_STORE_CONNECT_KEY_ID APP_STORE_CONNECT_ISSUER_ID APP_STORE_CONNECT_KEY_BASE64; do
  [[ -n "${!name:-}" ]] || { echo "Missing Actions secret: $name" >&2; exit 1; }
done
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "Invalid Apple team ID format." >&2; exit 1; }
[[ "$APP_STORE_CONNECT_KEY_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "Invalid App Store Connect key ID format." >&2; exit 1; }
[[ "$APP_STORE_CONNECT_ISSUER_ID" =~ ^[0-9a-fA-F-]{36}$ ]] || { echo "Invalid App Store Connect issuer ID format." >&2; exit 1; }
[[ "${GITHUB_RUN_NUMBER:-}" =~ ^[0-9]+$ && "${GITHUB_RUN_ATTEMPT:-}" =~ ^[0-9]+$ ]] || exit 1
api_key_b64="$APP_STORE_CONNECT_KEY_BASE64"
unset APP_STORE_CONNECT_KEY_BASE64
bundle='com.seniorlivingai.app'
temp="$(mktemp -d "$RUNNER_TEMP/slai-sign.XXXXXXXX")"
keychain="$temp/signing.keychain-db"
keychain_password="$(openssl rand -hex 32)"
api_dir="$HOME/.appstoreconnect/private_keys"
api_key="$api_dir/AuthKey_$APP_STORE_CONNECT_KEY_ID.p8"
profile_modern=""
profile_legacy=""
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  [[ -z "$profile_modern" ]] || rm -f "$profile_modern"
  [[ -z "$profile_legacy" ]] || rm -f "$profile_legacy"
  if [[ -e "$temp/owned-api-key" ]]; then rm -f "$api_key"; fi
  rm -rf "$temp"
}
trap cleanup EXIT
printf '%s' "$APPLE_CERTIFICATE_P12_BASE64" | base64 -D > "$temp/certificate.p12"
printf '%s' "$APPLE_PROFILE_BASE64" | base64 -D > "$temp/profile.mobileprovision"
security cms -D -i "$temp/profile.mobileprovision" > "$temp/profile.plist"
profile_name="$(/usr/libexec/PlistBuddy -c 'Print :Name' "$temp/profile.plist")"
profile_uuid="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$temp/profile.plist")"
profile_team="$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$temp/profile.plist")"
profile_app="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$temp/profile.plist")"
[[ "$profile_uuid" =~ ^[0-9a-fA-F-]{36}$ && "$profile_team" == "$APPLE_TEAM_ID" && "$profile_app" == "$APPLE_TEAM_ID.$bundle" ]] || {
  echo "The provisioning profile does not match the iOS app and team." >&2; exit 1;
}
# Reject development and ad-hoc profiles before attempting an App Store build.
python3 - "$temp/profile.plist" <<'PY'
import datetime, plistlib, sys
with open(sys.argv[1], 'rb') as f:
    p=plistlib.load(f)
if p['Entitlements'].get('aps-environment') != 'production':
    raise SystemExit("Enable Push Notifications on the App ID, regenerate the App Store Connect profile, and replace APPLE_PROFILE_BASE64.")
if p.get('ProvisionedDevices') or p.get('ProvisionsAllDevices') or p['Entitlements'].get('get-task-allow', False):
    raise SystemExit("Use an App Store Connect distribution provisioning profile.")
expiry=p['ExpirationDate']
if expiry.tzinfo is None:
    expiry=expiry.replace(tzinfo=datetime.timezone.utc)
if expiry <= datetime.datetime.now(datetime.timezone.utc):
    raise SystemExit("The provisioning profile has expired.")
PY
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 1800 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$temp/certificate.p12" -k "$keychain" -P "$APPLE_CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
security default-keychain -d user -s "$keychain"
mkdir -p "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"
profile_modern="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/$profile_uuid.mobileprovision"
profile_legacy="$HOME/Library/MobileDevice/Provisioning Profiles/$profile_uuid.mobileprovision"
cp "$temp/profile.mobileprovision" "$profile_modern"
cp "$temp/profile.mobileprovision" "$profile_legacy"

# No secret values are placed in project settings or committed to the repo.
# Clear raw signing inputs before the Xcode process; imported keychain remains.
unset APPLE_CERTIFICATE_P12_BASE64 APPLE_CERTIFICATE_PASSWORD APPLE_PROFILE_BASE64
rm -f "$temp/certificate.p12"
build_number="$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT"
xcodebuild -project SeniorLivingAI.xcodeproj -scheme SeniorLivingAI \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$temp/SeniorLivingAI.xcarchive" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" PROVISIONING_PROFILE_SPECIFIER="$profile_name" \
  CURRENT_PROJECT_VERSION="$build_number" archive

codesign -d --entitlements :- "$temp/SeniorLivingAI.xcarchive/Products/Applications/SeniorLivingAI.app" > "$temp/signed-entitlements.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :aps-environment' "$temp/signed-entitlements.plist")" == "production" ]] || {
  echo "Archive is missing the production APNs entitlement." >&2; exit 1;
}

app_path="$temp/SeniorLivingAI.xcarchive/Products/Applications/SeniorLivingAI.app"
python3 - "$app_path/Info.plist" <<'PYARCHIVE'
import plistlib, sys
p=plistlib.load(open(sys.argv[1], 'rb'))
assert set(p.get("UIBackgroundModes", [])) == {"voip", "audio"}, "Native calling background modes missing"
assert p.get("CFBundleShortVersionString") == "0.9.11", "Unexpected app version"
PYARCHIVE
test -d "$app_path/Frameworks/WebRTC.framework" || {
  echo "The native media framework was not embedded." >&2; exit 1;
}

python3 - "$temp/ExportOptions.plist" "$APPLE_TEAM_ID" "$profile_name" "$bundle" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'wb') as f:
    plistlib.dump({
        "method": "app-store-connect", "destination": "export",
        "signingStyle": "manual", "signingCertificate": "Apple Distribution",
        "teamID": sys.argv[2], "provisioningProfiles": {sys.argv[4]: sys.argv[3]},
        "manageAppVersionAndBuildNumber": False, "stripSwiftSymbols": True,
        "uploadSymbols": True
    }, f)
PY
xcodebuild -exportArchive -archivePath "$temp/SeniorLivingAI.xcarchive" \
  -exportOptionsPlist "$temp/ExportOptions.plist" -exportPath "$temp/export"
ipa="$temp/export/SeniorLivingAI.ipa"
test -f "$ipa"
# The upload-only API private key is written after compilation/export.
mkdir -p "$api_dir"
[[ ! -e "$api_key" ]] || { echo "API key already exists on runner; refusing to replace it." >&2; exit 1; }
touch "$temp/owned-api-key"
printf '%s' "$api_key_b64" | base64 -D > "$api_key"
unset api_key_b64
# Uploads a beta build to App Store Connect, not to public App Store review.
API_PRIVATE_KEYS_DIR="$api_dir" xcrun altool --upload-app --type ios --file "$ipa" \
  --apiKey "$APP_STORE_CONNECT_KEY_ID" --apiIssuer "$APP_STORE_CONNECT_ISSUER_ID"
echo "Upload accepted. Wait for processing in App Store Connect > TestFlight."
