"""Offline source/project validation; actual Swift tests and compilation run on macOS."""
from pathlib import Path
import json, plistlib, re, subprocess, xml.etree.ElementTree as ET
import yaml

root=Path(__file__).resolve().parents[1]
app=root/'SeniorLivingAI'
project=(root/'SeniorLivingAI.xcodeproj/project.pbxproj').read_text()
# Validate every object reference, configuration, source, scheme and resource.
ids=re.findall(r'^\s*([0-9A-F]{24}) /\* .*? \*/ = \{',project,re.M)
assert len(ids)==len(set(ids))>=25
assert set(re.findall(r'\b[0-9A-F]{24}\b',project))==set(ids)
for f in app.glob('*.swift'):
    assert f'path = "{f.name}"' in project
    assert f'/* build {f.name} */' in project
assert 'PRODUCT_BUNDLE_IDENTIFIER = com.seniorlivingai.app;' in project
assert 'MARKETING_VERSION = 0.9.10;' in project
assert 'IPHONEOS_DEPLOYMENT_TARGET = 16.0;' in project
assert 'TARGETED_DEVICE_FAMILY = "1,2";' in project
assert 'DEVELOPMENT_TEAM =' not in project
assert project.count('CODE_SIGN_ENTITLEMENTS = SeniorLivingAI/SeniorLivingAI.entitlements;')==2
assert plistlib.loads((app/'SeniorLivingAI.entitlements').read_bytes())=={'aps-environment':'$(SLAI_APS_ENVIRONMENT)'}
assert 'SLAI_APS_ENVIRONMENT = production;' in project and 'SLAI_APS_ENVIRONMENT = development;' in project
scheme=ET.parse(root/'SeniorLivingAI.xcodeproj/xcshareddata/xcschemes/SeniorLivingAI.xcscheme')
for elem in scheme.findall('.//BuildableReference'):
    assert elem.attrib['BlueprintIdentifier'] in ids
    assert elem.attrib['BuildableName']=='SeniorLivingAI.app'
assert '/* build LaunchScreen.storyboard */' in project and '/* build Assets.xcassets */' in project
ET.parse(app/'LaunchScreen.storyboard')
info=plistlib.loads((app/'Info.plist').read_bytes())
assert info['UILaunchStoryboardName']=='LaunchScreen'
assert info['CFBundleIdentifier']=='$(PRODUCT_BUNDLE_IDENTIFIER)'
assert info['CFBundleShortVersionString']=='$(MARKETING_VERSION)'
assert 'NSCameraUsageDescription' in info and 'NSMicrophoneUsageDescription' in info
assert 'NSAppTransportSecurity' not in info
assert 'UIBackgroundModes' not in info
for asset in ['AppIcon.appiconset','AppMark.imageset']:
    entries=json.loads((app/'Assets.xcassets'/asset/'Contents.json').read_text())
    for image in entries['images']:assert (app/'Assets.xcassets'/asset/image['filename']).is_file()
print("PASS Xcode source references, shared scheme, plist, launch storyboard and asset metadata")

security=(app/'AppSecurity.swift').read_text()
controller=(app/'DashboardViewController.swift').read_text()
scene=(app/'SceneDelegate.swift').read_text()
assert 'https://exrid.ca/senior-living-ai-dashboard/' in security
assert 'parts.user == nil, parts.password == nil' in security
assert 'parts.port == nil || parts.port == 443' in security
assert 'actions.count == 1' in security
assert 'AppSecurity.canNavigate(action.request.url)' in controller
assert 'AppSecurity.canNavigate(response.response.url)' in controller
assert 'decisionHandler(trusted ? .prompt : .deny)' in controller
assert 'frame.isMainFrame && AppSecurity.isAppPage(frame.request.url)' in controller
assert 'request.httpMethod = "GET"' in controller and 'webView.reload(' not in controller
assert 'allowsBackForwardNavigationGestures = false' in controller
assert 'runJavaScriptConfirmPanelWithMessage' in controller
assert 'completionHandler(false)' in controller and 'completionHandler(true)' in controller
assert 'configuration.websiteDataStore = .default()' in controller
assert 'forMainFrameOnly: true' in controller
assert '30_000_000_000' in controller and 'Task.isCancelled' in controller
assert 'sceneDidBecomeActive' in scene and '.load(' not in scene
assert 'privacyCover?.removeFromSuperview()' in scene
push=(app/'PushNotifications.swift').read_text()
delegate=(app/'AppDelegate.swift').read_text()
assert 'registerForRemoteNotifications()' in push and 'requestAuthorization(options:' in push
assert 'didRegisterForRemoteNotificationsWithDeviceToken' in delegate and 'UNUserNotificationCenterDelegate' in delegate
assert 'in: nil, in: .defaultClient' in controller
assert 'slai_kind' in delegate and 'UNNotificationDefaultActionIdentifier' in delegate
assert 'UserDefaults' not in push and 'URLSession' not in push
assert 'aps-environment' in (root/'tools/testflight.sh').read_text()
for token in ('URLCredential(trust:', 'NSAllowsArbitraryLoads', 'addScriptMessageHandler', 'registerForRemoteNotifications', 'PKPushRegistry', 'CXProvider'):
    assert token not in controller+scene+security
print("PASS static HTTPS restrictions, no native auth bridge, safe retry, confirm, user permission prompts and no unrestricted auth bridge or native VoIP capability")

for name in ('ios-build','ios-testflight'):
    workflow=yaml.load((root/'.github/workflows'/f'{name}.yml').read_text(),Loader=yaml.BaseLoader)
    assert set(workflow['on'])=={'workflow_dispatch'}
    assert workflow['permissions']=={'contents':'read'}
    job=next(iter(workflow['jobs'].values()))
    assert job['if']=="github.ref == 'refs/heads/main'"
    assert job['runs-on']=='macos-26-intel'
    assert job['timeout-minutes'] in ('20','30')
    for step in job['steps']:
        if 'uses' in step:assert step['uses']=='actions/checkout@v4' and step['with']['persist-credentials']=='false'
    if name=='ios-build':
        assert 'secrets.' not in str(workflow)
        assert 'CODE_SIGNING_ALLOWED=NO' in str(workflow)
        assert 'iphonesimulator' in str(workflow)
    else:
        assert 'tools/testflight.sh' in str(workflow)
        assert len(job['steps'][-1]['env'])==7
for path in (root/'tools').glob('*.sh'):subprocess.run(['bash','-n',str(path)],check=True)
script=(root/'tools/testflight.sh').read_text()
assert 'trap cleanup EXIT' in script
assert 'security cms -D' in script and 'profile_app' in script
assert 'xcodebuild -exportArchive' in script and 'xcrun altool --upload-app' in script
assert 'CODE_SIGN_STYLE=Manual' in script and 'rm -rf "$temp"' in script
assert 'unset APPLE_CERTIFICATE_P12_BASE64 APPLE_CERTIFICATE_PASSWORD APPLE_PROFILE_BASE64' in script
assert not re.search(r'BEGIN (?:RSA |EC )?PRIVATE KEY',script)
print("PASS manual, bounded unsigned and signed workflow syntax/configuration; no credentials or automatic publish")

for f in root.rglob('*'):
    if not f.is_file():continue
    assert f.suffix.lower() not in {'.p8','.p12','.cer','.pem','.key','.csr','.mobileprovision','.ipa','.b64'},f
print("PASS no signing materials, binaries or service-account files in source")
print("LIMIT: Swift compiler, Xcode, iPhone, Apple account and hosted build are not available locally. Swift policy tests and actual compilation are pending the GitHub workflow.")
