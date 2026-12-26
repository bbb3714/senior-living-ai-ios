# v0.9.9.2 / iOS TestFlight 0.9.11 — Native incoming calls

Read **IOS_NATIVE_CALLING_GUIDE.md** first. This is an upgrade to the existing repository and provisioned app, not a new project. The previous documentation below is historical. Run the unsigned Verify Build before using signing secrets or enabling the server preview. The existing alert/Android paths remain separate. A pinned native WebRTC binary dependency is new and needs export-compliance review.

# v0.9.9.1 — iPhone message notifications (TestFlight version 0.9.10)

This is the **upgrade** to an existing repository and Apple app. Do not re-enroll or create a new App ID. Read IOS_PUSH_NOTIFICATIONS_GUIDE.md (included in this source package) first. Use the same repository, certificate and App Store Connect API secrets; update only the distribution profile secret after enabling the Push Notifications capability. The APNs server key belongs only on the WordPress host. The original foundation setup below is retained for reference; for this release the hosted runner is macos-26-intel and the production APNs entitlement is required.

# iPhone & iPad foundation — build without owning a Mac

**Senior Living AI v0.9.9 preview | December 24, 2026**

The Android app and WordPress v0.9.8.11 passed the owner's previous acceptance
tests. Do not update either for this milestone. The iOS app uses the existing
HTTPS login and dashboard with the same server authority. No credentials,
personal records, Firebase files, certificates or Apple signing keys ship
with this source.

## Step 1 — Free unsigned cloud build (do this first)

1. Extract the iOS source ZIP on Windows. Inside the ios-app folder you
   should see SeniorLivingAI.xcodeproj, SeniorLivingAI, tests, tools,
   .github, and this guide.
2. Create or sign into a free GitHub account at https://github.com.
3. Create a new **private** repository named `senior-living-ai-ios` at
   https://github.com/new. Choose Private. Do not add a README, license,
   or .gitignore (the ZIP has these already).
4. Check Git for Windows by running `git --version` in PowerShell.
   If missing, install Git for Windows from https://git-scm.com/download/win.
   Open a new PowerShell window afterward.
5. Open PowerShell in the extracted **ios-app** folder (File Explorer:
   type `powershell` in the address bar). Run:

   ```powershell
   git init -b main
   git add .
   git status
   git commit -m "Senior Living AI iOS foundation v0.9.9"
   git remote add origin https://github.com/YOUR_GITHUB_USERNAME/senior-living-ai-ios.git
   git push -u origin main
   ```

   Replace YOUR_GITHUB_USERNAME with your real GitHub username. If Git asks
   for your name/email, set them for this repository with `git config
   user.name "Your Name"` and `git config user.email "YOUR_GITHUB_EMAIL"`
   (you can use GitHub's no-reply email), then retry the commit. If Git
   requests login, use its normal browser sign-in. Never share a password
   or access token in chat. If you already created a repo with an initial
   commit, stop and ask before merging or overwriting it.

   Optional easier interface: GitHub Desktop can add the local Git repository
   and publish it privately instead. Ensure .github/workflows/ios-build.yml
   is uploaded along with the full source.
6. On GitHub, open your private repository > Actions. Select
   **iOS Foundation - Verify Build** > Run workflow > main > Run workflow.
   If workflows are disabled, enable actions for this private repo first.
   The macos-26 hosted runner runs actual Swift policy tests and compiles
   the iOS simulator app in Xcode. It has a 20-minute timeout and no automatic
   trigger. GitHub includes some compute on Free; macOS runners consume the
   included compute faster than Linux. Review GitHub billing and set its
   budget to stop at the included allowance before running. Extra usage can
   cost money. See https://docs.github.com/en/billing/concepts/product-billing/github-actions
   and https://docs.github.com/en/actions/reference/runners/github-hosted-runners .
7. Wait for green success (or click the failed step and copy the Xcode errors
   with any secrets omitted). Send a screenshot of the Actions result to
   continue. This is not an installable IPA.

**Do not pay for Apple enrollment before we have confirmed the first build.**
No external secret, Firebase project or payment is required to run the initial
compile check within your available GitHub allowance.

## Step 2 — When the first build passes: TestFlight installation

Full-speed native push/call testing and distribution require a paid Apple
Developer Program membership. Apple currently lists US$99/year, with the local
price at enrollment. See https://developer.apple.com/programs/enroll/ .
An account holder must accept Apple's agreements and complete verification.
The preview does not use or upload any paid service automatically.

You can complete the steps below from Windows and your iPhone. We can guide
them one at a time after enrollment; there is no need to create keys now.

1. Register an explicit iOS App ID in Apple Developer > Certificates,
   Identifiers & Profiles > Identifiers. Use `com.seniorlivingai.app` **if
   Apple confirms it is available**. If unavailable, choose a new identifier
   and update the Xcode target, signing script, profile and tests together
   before any signed builds. Do not enable push/VoIP capabilities yet.
2. In App Store Connect > Apps, create an iOS app record and select that
   bundle ID; choose an available name and a private internal SKU. Do not
   submit it for App Store review. An individual developer's legal name
   may appear as seller; consider organization enrollment if applicable.
3. Create an Apple Distribution certificate via Apple's certificate portal.
   Since you have no Mac, generate an encrypted RSA private key and CSR
   locally using OpenSSL (available from Git for Windows or another trusted
   installation). The commands below assume OpenSSL is on PATH and the
   directory is private and **outside** the Git repository:

   ```powershell
   $signing = Join-Path $env:USERPROFILE "slai-ios-signing"
   New-Item -ItemType Directory -Force $signing | Out-Null
   Set-Location $signing
   openssl req -new -newkey rsa:2048 -keyout distribution-private.pem -out distribution.csr -subj "/CN=Senior Living AI Distribution"
   ```

   Choose a strong private-key passphrase. Upload only the CSR to the Apple
   portal; never upload the private key. Download the distribution certificate
   as distribution.cer into this private directory. Convert DER to PEM and
   create a password-protected P12. (If OpenSSL is not recognized, locate
   openssl.exe inside Git for Windows; stop if the command fails.)

   ```powershell
   openssl x509 -inform DER -in distribution.cer -out distribution-cert.pem
   openssl pkcs12 -export -inkey distribution-private.pem -in distribution-cert.pem -out distribution.p12
   ```

   Remember the separate P12 export password. If the certificate import on
   Xcode's macOS runner fails, troubleshoot format/chain specifically;
   do not disable signing or TLS. Store the private key and P12 securely
   offline. Apple certificates and signing keys identify your team.
4. Create an **App Store Connect** distribution provisioning profile with
   the same explicit bundle ID and certificate. Download it as
   `SeniorLivingAI.mobileprovision`. The documentation is
   https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/ .
5. Create a team App Store Connect API key with appropriate upload access
   (App Manager/approved role), in Users and Access > Integrations.
   Record the key ID, issuer ID, and download its .p8 once. Keep them
   private. The account holder may need to request API access.
6. In your private GitHub repository, Settings > Secrets and variables >
   Actions > New repository secret, add these seven values **only** when
   ready to build TestFlight:

   | Secret | Value |
   |---|---|
   | APPLE_TEAM_ID | Apple Developer team ID |
   | APPLE_CERTIFICATE_P12_BASE64 | Base64 of password-protected distribution.p12 |
   | APPLE_CERTIFICATE_PASSWORD | P12 export password |
   | APPLE_PROFILE_BASE64 | Base64 of the App Store Connect .mobileprovision |
   | APP_STORE_CONNECT_KEY_ID | API key ID |
   | APP_STORE_CONNECT_ISSUER_ID | API issuer ID |
   | APP_STORE_CONNECT_KEY_BASE64 | Base64 of the API .p8 |

   From the private Windows folder, use PowerShell to copy base64 to your
   clipboard, for example:
   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $signing "distribution.p12"))) | Set-Clipboard
   ```
   Paste into its GitHub secret value and save. For the other two files,
   replace distribution.p12 with the actual downloaded filenames.
   Clear the clipboard afterward (`Set-Clipboard -Value ""`).

   Do not commit any of these materials, paste them into public issues,
   send them in chat, or put them into WordPress. The .gitignore is an
   extra precaution, not a security boundary. Use only the private
   repository under your control, check repository access, and run
   the signing workflow only on reviewed main branch source.
7. Run Actions > **iOS Foundation - TestFlight** explicitly after the unsigned
   build succeeds and all signing values are configured. It validates profile
   type, bundle ID, expiry and team, installs the certificate temporarily,
   compiles and signs an archive, exports an IPA, uploads it to App Store
   Connect, and removes temporary credentials from the runner. It does not
   publish the public app. The workflow has not been exercised with a real
   Apple account yet. If a build/upload fails, report its error without
   secrets. Upload acceptance is not proof that Apple processing succeeded.
8. When the build appears in App Store Connect > TestFlight, complete any
   export-compliance questions honestly, add yourself as an internal tester
   and install TestFlight from the iPhone App Store. Open your invitation
   to install Senior Living AI. Apple may ask for additional information,
   and external testing may require beta review. No device UDID is needed
   for TestFlight. See https://developer.apple.com/testflight/ .

## On-device acceptance (only after TestFlight installation)

- Launch and see the native app icon/brand, then login/dashboard. There is
  no Safari address bar. Test one incorrect password and then successful login.
- Check remember-me across closing and reopening, protected access after
  sign-out, logout cancellation and confirmation. Verify correct family
  member/residence and permission boundaries with test accounts.
- Test all four family footer tabs, family photos/slideshow, messages,
  notifications displayed within the dashboard, and profile. Test photo
  picker. Use the existing web permission controls for foreground mic and
  camera tests; the iPhone's OS and WebKit remain authoritative.
- Activate airplane mode and reopen: initial load should fail gracefully
  (maximum launch wait 30 seconds), retry must perform a new safe GET.
  Reconnect and retry. Lock/unlock: no forced native reload; session
  validity and web dashboard refresh remain controlled by the server.
- Test iPhone portrait/landscape, larger system text and iPad where available.
  The native privacy cover should hide dashboard content from typical app
  switcher snapshots; it is not screenshot prevention.
- Tap password-reset (email link may open in Safari). Test resident login
  as appropriate; the always-listening voice function and browser media
  feature parity are NOT yet confirmed on iOS.
- Foreground voice/video compatibility may differ on WKWebView. No native
  background push or locked-screen calling is part of this release, and
  no APNs device registration should appear.
- Verify Android v0.9.8.10 remains registered and continues its already
  tested locked-screen calling and notifications. No database migration.

## Security and scope

The WKWebView uses standard first-party cookies, server role/membership
permissions, HTTPS with Apple's standard App Transport Security and normal
certificate validation. Only the configured login/dashboard paths and WP
logout are allowed to be the main document; known HTTPS media subframes may
render within the dashboard. Same-origin webpage JavaScript uses the
existing APIs directly; no native bridge grants credentials or privileges,
no custom certificate bypass, no browser-history/form replay, no third-party
tracking SDK. Camera/mic capture requests from third-party frames are denied.
Native permission prompts are user-controlled and occur when needed rather
than at installation. The login path follows the plugin's standard page slug;
if your WordPress pages were renamed, adjust the allowlist explicitly.

The App Store requires meaningful functionality beyond a repackaged website.
This stage is a foundation, not a finished public App Store product.
Native PushKit/CallKit/WebRTC and APNs come in later milestones; do not use
VoIP pushes for messages. Public App Store release also needs a privacy
policy, correct App Privacy and export-compliance answers, metadata,
account management review and actual device testing. No approval guarantee.

## Next milestone

v0.9.9.1: iOS APNs registration with secure account binding, automatic
token refresh/unregistration, privacy-preserving background notifications.
v0.9.9.2: PushKit/CallKit incoming native calls and native media.
v0.9.9.3: permissions and iPad/notification polish.
