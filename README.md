# v0.9.9.2 / iOS TestFlight 0.9.11 — Native incoming calls

Read **IOS_NATIVE_CALLING_GUIDE.md** first. This is an upgrade to the existing repository and provisioned app, not a new project. The previous documentation below is historical. Run the unsigned Verify Build before using signing secrets or enabling the server preview. The existing alert/Android paths remain separate. A pinned native WebRTC binary dependency is new and needs export-compliance review.

# v0.9.9.1 — iPhone message notifications (TestFlight version 0.9.10)

This is the **upgrade** to an existing repository and Apple app. Do not re-enroll or create a new App ID. Read IOS_PUSH_NOTIFICATIONS_GUIDE.md (included in this source package) first. Use the same repository, certificate and App Store Connect API secrets; update only the distribution profile secret after enabling the Push Notifications capability. The APNs server key belongs only on the WordPress host. The original foundation setup below is retained for reference; for this release the hosted runner is macos-26-intel and the production APNs entitlement is required.

# Senior Living AI v0.9.9 — iOS Foundation Preview

This is a standalone Xcode source project for iPhone and iPad. It deliberately
uses the accepted WordPress plugin **v0.9.8.11** and existing Android APK
**v0.9.8.10** without modifying either. No APK rebuild, WordPress plugin upload,
Firebase settings or assetlinks change is required.

- Bundle ID proposal: `com.seniorlivingai.app` (must be available in your Apple developer account)
- Minimum device OS: iOS/iPadOS 16.0
- Build: Xcode with iOS SDK 26 or newer, on a GitHub-hosted macOS runner
- Trusted launch: `https://exrid.ca/senior-living-ai-dashboard/`
- Swift/UIKit + WKWebView, standard WordPress login and cookies, no external packages
- Native launch/retry screen, no browser address bar, safe-area layout, app-switcher privacy cover
- Same-origin app navigation, standard WordPress sign-out with confirmation,
  system media permission prompts only for the authorized main app page
- No APNs, PushKit, CallKit, native notifications, background push registration,
  or native calls yet. Existing in-dashboard web call behavior needs iPhone testing.
- Password-reset email links may open in Safari; no universal-link handoff in this stage.

**First action:** read IOS_SETUP_GUIDE.md and run the free-within-allowance
`iOS Foundation - Verify Build` workflow. This is an unsigned simulator build;
it cannot install on your iPhone. No Apple account or signing secrets are
required for the first run. The optional, separately triggered TestFlight
workflow is for the later paid-membership and signing step only.

No physical iPhone, Xcode or Swift compiler was available in the development
workspace. The source, project structure and security invariants were checked
offline. Actual Swift compilation, iOS UI, server login and media behavior
must be verified on the hosted Mac and your device. Do not submit this preview
for public App Store review.
