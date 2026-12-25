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
