# Senior Living AI v0.9.9.1 — iPhone message notifications
December 25, 2026 · Preview for TestFlight

## Scope
The working WordPress v0.9.8.12, Android v0.9.8.10 and iOS foundation v0.9.9 are the baseline. This milestone adds standard Apple Push Notification service (APNs) alerts for **new family text messages and residence messages/notifications**. It does not add PushKit, CallKit, native incoming calls, reminders, photos or other notification categories on iPhone. Existing browser calling, Android notifications and resident unread badges stay intact.

The WordPress plugin version is **0.9.9.1**. The iOS app version shown by Apple is **0.9.10** (Apple requires a three-part marketing version). Same bundle ID: `com.seniorlivingai.app`. No new Apple membership, Firebase project, signing certificate or paid notification service is needed.

## Stage 1 — Prepare Apple Developer credentials (Windows)
1. Sign in to [Apple Developer account](https://developer.apple.com/account/resources/identifiers/list) as the existing Account Holder.
2. Identifiers → Senior Living AI (com.seniorlivingai.app) → Edit → enable **Push Notifications** → Save/Confirm. Do not create a new App ID or change the bundle ID. Do not create an SSL push certificate; token authentication is used.
3. In Certificates, Identifiers & Profiles → Keys → +, name the key `Senior Living AI APNs`. Select Apple Push Notification service (APNs) and Configure. Choose **Production** (TestFlight uses production). Choose **Topic Specific** and select the app topic `com.seniorlivingai.app` if that choice is available. A production Team Scoped APNs key works too, but has broader access; prefer topic-specific.
4. Register and download the new `AuthKey_<KEY_ID>.p8`. Keep it secure; Apple only provides the private key download once. Record its APNs Key ID and your existing Apple Team ID (not the App Store Connect issuer ID).
5. **This is not the App Store Connect API key already used by GitHub.** The APNs .p8 belongs only on the backend, never in Git, the iOS app, the public website, WordPress uploads, the GitHub TestFlight secrets or chat. No private key needs to be sent to the assistant.
6. In Profiles, regenerate/edit the existing **App Store Connect distribution** provisioning profile for the same App ID and existing Apple Distribution certificate, or create a new App Store Connect profile for that existing certificate. Download the new .mobileprovision. Enabling the capability invalidates profiles for that App ID. Do not revoke the existing certificate or upload key.
7. Update just the GitHub Actions secret `APPLE_PROFILE_BASE64`. In Windows PowerShell, replace the example path with the downloaded profile, then copy its encoded contents directly to your clipboard:
   ```powershell
   $profile = "C:\Users\YOUR_NAME\Downloads\SeniorLivingAI.mobileprovision"
   Set-Clipboard -Value ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($profile)))
   ```
   GitHub → your private senior-living-ai-ios repository → Settings → Secrets and variables → Actions → APPLE_PROFILE_BASE64 → Edit → paste → Update secret. Clear the clipboard once saved:
   ```powershell
   Set-Clipboard -Value ""
   ```
   All six other existing Actions secrets stay unchanged. The signing script checks the profile team, bundle, distribution type, expiry, and production aps-environment before building; it verifies the signed archive contains the production entitlement.

## Stage 2 — Install the WordPress preview and configure APNs
1. Back up the working WordPress plugin and database. Upload `senior-living-ai-0.9.9.1-preview.zip` via Plugins → Add Plugin → Upload Plugin and replace the existing plugin; do not uninstall. Keep the previous plugin ZIP for rollback. The independent iOS tables are created on activation or the next administrator visit. Android tables are unchanged.
2. Use cPanel File Manager to create a private directory outside `public_html` (outside all served document roots), such as `/home/CPANEL_USERNAME/slai-secrets/`. Upload only the APNs .p8 file there. Restrict permissions to the hosting account/PHP process (file 0600; directory 0700 when the account owns PHP). Do not make the key public or loosen to world-readable. Verify its real path.
3. In the existing `wp-config.php`, above the final stop-editing/WordPress bootstrap line, add these three definitions using your actual values:
   ```php
   define('SLAI_APNS_TEAM_ID', 'YOURTEAMID');
   define('SLAI_APNS_KEY_ID', 'YOURKEYID');
   define('SLAI_APNS_KEY_FILE', '/home/CPANEL_USERNAME/slai-secrets/AuthKey_YOURKEYID.p8');
   ```
   The two IDs must each be 10 uppercase alphanumeric characters. Do not change the existing Firebase constants.
4. WordPress Admin → Senior Living AI → **iPhone notifications**. It should report Database Ready and APNs Configured. Enable iPhone message notifications and Save. It starts disabled, independent of the Android push switch. If configuration is not recognized, check the path, file permissions, key type, actual Team ID/Key ID, PHP OpenSSL and PHP cURL HTTP/2 support. A configured status is not a successful APNs connection.
5. The host must permit outbound HTTPS/HTTP2 to api.push.apple.com:443. Use your existing minute WP-Cron configuration to process queued retries. Keep server time accurate. No port forwarding or additional web service is required.

## Stage 3 — Update the existing GitHub repository and TestFlight
Extract the new iOS source ZIP to a separate folder. Copy the contents of its ios-app folder over the existing local Git working copy (do not delete its hidden .git directory, do not initialize another repository). Update the hidden .github/workflows directory too. The archive contains source and scripts only; no signing credentials. Verify `git status` shows only intended source, workflows, tests and documentation. In the existing iOS working folder:
```powershell
git add .
git commit -m "Senior Living AI iOS push notifications v0.9.9.1"
git push origin main
```
Use the same private repository and credentials already configured. If the user had to use the device authentication mode previously, the same Git Credential Manager option can be used. No Android update is needed.

1. GitHub Actions → iOS Foundation - Verify Build → Run workflow on main. It uses macos-26-intel (same runner family as the owner's working build). Wait for success; if compilation fails, expand the exact failing step and share the error (never secrets).
2. GitHub Actions → iOS Foundation - TestFlight → Run workflow on main. It retains the existing seven secrets, updated profile, and manual-only upload. The source's version is 0.9.10, and the CI run number/attempt produces a distinct build string.
3. After success, open App Store Connect → Senior Living AI → TestFlight. Wait for build processing, resolve any accurate export compliance questions based on the actual app, add the build to the existing internal test group if it is not automatic, and install the update in TestFlight on the iPhone. No public App Store submission is needed.

## Stage 4 — Test the new feature
1. Open the updated iPhone app and sign in to the family account. On the authenticated dashboard, iOS asks permission for alerts; choose Allow if you want them. It registers with APNs automatically and uses the current WordPress session to bind its token. No code entry.
2. Profile → **iPhone notifications** should eventually show Notifications enabled on this iPhone. Manage iPhone notifications opens the real iOS notification settings. If you deny permission, re-enable in Settings and reopen the app. The app checks again on foreground and periodically while in the authenticated dashboard.
3. WordPress Admin → Senior Living AI → iPhone notifications: verify Registered devices is at least 1 and Latest registration is Device registered. This can take a few seconds. If not, check profile status, diagnostics, signed build entitlement, connectivity and that the website plugin is updated. If the REST nonce has expired after a very long foreground session, reopen/reload the app through its normal safe path.
4. Send a family message from the resident dashboard to the signed-in family member with the iPhone unlocked. Wait for the banner (or in-app message notice if already viewing the conversation).
5. Lock the iPhone for 15 minutes and send another family message. Confirm a generic Senior Living AI notification appears. Tap it, unlock normally if requested, and verify the family Messages area opens through the current authorized dashboard. If a call or another dialog is active, the app leaves it intact rather than interrupting it. On a cold launch or expired session, authentication may be required first.
6. Send a residence message addressed to this family account. Verify its notification and Residence messages inbox on tap. Send to a different family account; the first iPhone must not get that account's alert.
7. Deny iPhone notification permission in Settings, reopen the app, send a new message; no visible notification. Re-enable and reopen; registration resumes. No special permissions or device codes. 
8. Sign out of the family account and send it another message; there should be no new notification for the revoked session. Sign in as another family account, verify independent recipients and the correct current dashboard. Already delivered notifications are cleared on confirmed signout; an alert already accepted by APNs cannot be recalled. The content of an APNs alert is always generic.
9. Verify resident family message badges and normal calls remain working, including Android background messages and Android locked-screen incoming calls as before. iPhone native calls are not part of this release.
10. Review WordPress APNs diagnostics: HTTP 200 means APNs accepted the alert, not that iOS displayed it. BadDeviceToken or DeviceTokenNotForTopic points to environment/topic mismatch; 403 usually means key/team/authentication configuration; 410 is removed from the registry if the exact binding is still current. Temporary network/429/5xx errors retry up to three total attempts within the five-minute lifetime. APNs is best-effort; Focus, notifications disabled, offline devices, and system scheduling can affect display and timing. Do not use these notifications for urgent or emergency communication.

## Architecture and privacy
- Independent iOS registry and outbox; only the pre-existing committed-message enqueue hook invokes Apple message work, without changing FCM authorization, dispatch or native call code.
- Authenticated HTTPS WordPress REST session and nonce are required. No native credentials, pairing codes, APNs token in page globals, native script message handler, or persistent token cache in iOS. The token is passed as an argument into a constrained isolated WKWebView context. The backend upserts a unique token and rotates binding on account/session changes. Queue rows retain the binding and are reauthorized through the existing message and residence authorization checks immediately before send. 
- Standard visible APNs alert, sound, production environment. No message body, name, photo, residence, account ID, event ID, navigation URL or call token in the alert payload. A fixed category routes into already-authorized dashboard UI, via the existing notification hash route. Apple receives the necessary APNs device token and generic alert.
- Provider JWT uses ES256 P-256 JOSE signature, cached for 45 minutes in a private WordPress transient; the .p8 signing key itself remains outside the website and database. Protect database backups and avoid production query/debug logging. No device token or key is shown in the admin diagnostics. 
- Enqueue after committed message, independent Apple worker after the Android urgent worker; bounded network timeouts and minute-cron fallback. Expiry five minutes, per-event collapse ID for retries, invalid session cleanup. APNs can coalesce offline notifications; the website's actual unread count remains authoritative. No emergency-delivery promise. No background silencing or forced user permissions.
- The backend uses production APNs only in this milestone. Debug simulator build verifies compilation, not real delivery.

## Verification status
Offline: Xcode project refs, entitlements and signing workflow source; Node executed the embedded JS with mock authenticated dashboard responses; SQLite exercised actual enqueue SQL shape; cryptographic P-256 DER/JOSE format checked with real fixture keys; compared WP plugin with previous ZIP and verified Android FCM source changes limited to independent hook and marker. PHP CLI, Xcode and real iPhone/APNs network are unavailable here; actual PHP runtime, macOS build, signed export and physical device delivery are not verified yet. The PHP crypto fixture can be run in a suitable local development environment. See test-evidence/ios-push-0991.

## Rollback
Disable just iPhone notifications in WordPress Admin; keep Android enabled. If necessary restore the v0.9.8.12 plugin ZIP (back up first). No automatic table deletion, no need to revoke Apple signing/upload credentials. The prior iOS foundation may be selected in TestFlight if still available. Disable/delete the dedicated APNs key only if no longer needed or exposed; never revoke unrelated keys.

## Official Apple references
- Registering your app with APNs: https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns
- Enable capabilities: https://developer.apple.com/help/account/identifiers/enable-app-capabilities/
- Create an APNs key: https://developer.apple.com/help/account/keys/create-a-private-key/
- APS environment: https://developer.apple.com/documentation/bundleresources/entitlements/aps-environment
- Provider tokens: https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns
- Sending notifications: https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns
- Version number: https://developer.apple.com/help/glossary/version-number/
