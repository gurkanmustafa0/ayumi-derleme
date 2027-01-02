#!/usr/bin/env bash



















set -euo pipefail

PKG="${1:?usage: make-xcodeproj.sh <Myapp.swiftpm> <output-dir>}"
OUT="${2:?usage: make-xcodeproj.sh <Myapp.swiftpm> <output-dir>}"
BUNDLE_ID="${MYAPP_BUNDLE_ID:?set MYAPP_BUNDLE_ID}"
BUILD="${MYAPP_BUILD:?set MYAPP_BUILD}"
TEAM_ID="${MYAPP_TEAM_ID:-}"
VERSION="${MYAPP_VERSION:-1.0}"
TRIAL="${MYAPP_TRIAL:-}"

[[ "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || { echo "bad MYAPP_BUNDLE_ID: $BUNDLE_ID" >&2; exit 2; }
[[ "$BUILD" =~ ^[1-9][0-9]{0,8}$ ]] || { echo "bad MYAPP_BUILD: $BUILD" >&2; exit 2; }
[[ -z "$TEAM_ID" || "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "bad MYAPP_TEAM_ID (10 letters/digits)" >&2; exit 2; }
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || { echo "bad MYAPP_VERSION: $VERSION" >&2; exit 2; }


if [ "$TRIAL" = 1 ]; then
  [[ "$BUNDLE_ID" == *.deneme ]] || { echo "refusing: trial build needs a bundle id ending in .deneme, got $BUNDLE_ID" >&2; exit 2; }
  [ "${MYAPP_UITESTS:-}" != 1 ] || { echo "refusing: no UI tests in a trial build" >&2; exit 2; }
else
  [ -z "$TRIAL" ] || { echo "bad MYAPP_TRIAL: $TRIAL" >&2; exit 2; }
  [[ "$BUNDLE_ID" != *.deneme* ]] || { echo "refusing: $BUNDLE_ID is the trial copy's id; set MYAPP_TRIAL=1" >&2; exit 2; }
fi
[ -d "$PKG/Core" ] && [ -d "$PKG/App" ] || { echo "not a make-playground.sh package: $PKG" >&2; exit 2; }
[ ! -e "$OUT" ] || { echo "refusing: $OUT already exists" >&2; exit 2; }

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"


LOCATION_TEXT="$(sed -n 's/.*locationWhenInUse(purposeString: "\([^"]*\)").*/\1/p' "$ROOT/tools/playground/Package.swift.template")"
[ -n "$LOCATION_TEXT" ] || { echo "location purpose text not found in Package.swift.template" >&2; exit 2; }
HEALTH_TEXT="Uyku, adım, kilo ve antrenmanlarını günlük planına eklemek için."

mkdir -p "$OUT/Sources"
cp -R "$PKG/Core" "$OUT/Sources/Core"
cp -R "$PKG/App" "$OUT/Sources/App"


[ -f "$ROOT/App/Today/WidgetSnapshot.swift" ] || { echo "App/Today/WidgetSnapshot.swift missing" >&2; exit 2; }
if [ "$TRIAL" != 1 ]; then
  cp -R "$ROOT/Widget" "$OUT/Widget"
  cp "$ROOT/App/Today/WidgetSnapshot.swift" "$OUT/Widget/WidgetSnapshot.swift"
  cp "$ROOT/App/Today/TUSLiveActivityAttributes.swift" "$OUT/Widget/TUSLiveActivityAttributes.swift"
  cp "$ROOT/App/Today/PlanCountdownAttributes.swift" "$OUT/Widget/PlanCountdownAttributes.swift"


  python3 -c 'import sys, wave; w = wave.open(sys.argv[1], "wb"); w.setparams((1, 2, 8000, 800, "NONE", "")); w.writeframes(bytes(1600)); w.close()' "$OUT/Sources/App/sessiz.wav"
fi

GROUP_ID="group.$BUNDLE_ID.shared"


ICONSET="$OUT/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$ICONSET"
printf '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' > "$OUT/Assets.xcassets/Contents.json"
cat > "$ICONSET/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "icon.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
if [ -f "$ROOT/tools/testflight/AppIcon.png" ]; then
  cp "$ROOT/tools/testflight/AppIcon.png" "$ICONSET/icon.png"
elif command -v xcrun >/dev/null; then
  xcrun swift "$HERE/make-icon.swift" "$ICONSET/icon.png"
else
  echo "no icon: add tools/testflight/AppIcon.png or run on macOS" >&2
fi

TEAM_LINE=""
[ -n "$TEAM_ID" ] && TEAM_LINE="        DEVELOPMENT_TEAM: $TEAM_ID"







APP_REQ_LINE=""
WIDGET_REQ_LINE=""
if [ -n "$TEAM_ID" ]; then
  printf 'designated => identifier "%s" and anchor apple generic and certificate leaf[subject.OU] = "%s"\n' "$BUNDLE_ID" "$TEAM_ID" > "$OUT/Myapp.req"
  printf 'designated => identifier "%s" and anchor apple generic and certificate leaf[subject.OU] = "%s"\n' "$BUNDLE_ID.widget" "$TEAM_ID" > "$OUT/MyappWidget.req"
  APP_REQ_LINE='        OTHER_CODE_SIGN_FLAGS: "--requirements $(SRCROOT)/Myapp.req"'
  WIDGET_REQ_LINE='        OTHER_CODE_SIGN_FLAGS: "--requirements $(SRCROOT)/MyappWidget.req"'
fi



DISPLAY_NAME="Ayumi"
WIDGET_DEP="    dependencies:
      - target: MyappWidget"
GROUP_PLIST="        NSSupportsLiveActivities: true
        MyappAppGroup: \"$GROUP_ID\"
        CFBundleURLTypes:
          - CFBundleURLName: \"$BUNDLE_ID.widget-route\"
            CFBundleURLSchemes:
              - myapp-widget
          - CFBundleURLName: \"$BUNDLE_ID.return\"
            CFBundleURLSchemes:
              - ayumi"
ENTITLEMENTS="    entitlements:
      path: Myapp.entitlements
      properties:
        com.apple.developer.healthkit: true
        com.apple.developer.healthkit.access: []
        com.apple.security.application-groups:
          - \"$GROUP_ID\""
CONDITIONS=" MYAPP_HEALTHKIT MYAPP_WIDGET"
if [ "$TRIAL" = 1 ]; then
  DISPLAY_NAME="Ayumi Deneme"

  GROUP_PLIST="        CFBundleURLTypes:
          - CFBundleURLName: \"$BUNDLE_ID.return\"
            CFBundleURLSchemes:
              - ayumi-deneme"
  WIDGET_DEP="" ENTITLEMENTS="" CONDITIONS="" WIDGET_REQ_LINE=""
fi

cat > "$OUT/project.yml" <<YAML

name: Myapp
options:
  deploymentTarget:
    iOS: "17.0"
  createIntermediateGroups: true


  developmentLanguage: tr
targets:
  Myapp:
    type: application
    platform: iOS
    deploymentTarget: "17.0"
    sources:
      - path: Sources
      - path: Assets.xcassets
$WIDGET_DEP
    scheme: {}
    info:
      path: Info.plist
      properties:
        CFBundleDevelopmentRegion: tr



        CFBundleLocalizations: [tr]
        CFBundleDisplayName: $DISPLAY_NAME
        CFBundleName: Myapp
        CFBundleShortVersionString: "\$(MARKETING_VERSION)"
        CFBundleVersion: "\$(CURRENT_PROJECT_VERSION)"
        LSRequiresIPhoneOS: true
        ITSAppUsesNonExemptEncryption: false
        NSHealthShareUsageDescription: "$HEALTH_TEXT"
        NSHealthUpdateUsageDescription: "Ayumi Sağlık'a veri yazmaz; yalnız okuduğu verileri günlük planına ekler."
        NSLocationWhenInUseUsageDescription: "$LOCATION_TEXT"
$GROUP_PLIST
        NSCalendarsFullAccessUsageDescription: "Takvimindeki etkinlikleri günlük plana meşgul saat olarak eklemek ve senin seçtiğin işleri takvime yazmak için."
        UILaunchScreen: {}
        UIApplicationSceneManifest:
          UIApplicationSupportsMultipleScenes: true
        UISupportedInterfaceOrientations:
          - UIInterfaceOrientationPortrait
          - UIInterfaceOrientationLandscapeLeft
          - UIInterfaceOrientationLandscapeRight
        UISupportedInterfaceOrientations~ipad:
          - UIInterfaceOrientationPortrait
          - UIInterfaceOrientationPortraitUpsideDown
          - UIInterfaceOrientationLandscapeLeft
          - UIInterfaceOrientationLandscapeRight
$ENTITLEMENTS
    settings:
      base:
        PRODUCT_NAME: Myapp
        PRODUCT_MODULE_NAME: AppModule
        PRODUCT_BUNDLE_IDENTIFIER: $BUNDLE_ID
        MARKETING_VERSION: "$VERSION"
        CURRENT_PROJECT_VERSION: "$BUILD"
        TARGETED_DEVICE_FAMILY: "1,2"
        IPHONEOS_DEPLOYMENT_TARGET: "17.0"
        SWIFT_VERSION: "5.0"
        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "\$(inherited)$CONDITIONS"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        GENERATE_INFOPLIST_FILE: NO
        CODE_SIGN_STYLE: Automatic
        SUPPORTS_MACCATALYST: NO
        SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD: NO
        SUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD: NO
$TEAM_LINE
$APP_REQ_LINE
YAML

[ "$TRIAL" = 1 ] || cat >> "$OUT/project.yml" <<YAML
  MyappWidget:
    type: app-extension
    platform: iOS
    deploymentTarget: "17.0"
    sources:
      - path: Widget
    info:
      path: Widget-Info.plist
      properties:
        CFBundleDisplayName: Ayumi
        CFBundleName: MyappWidget
        CFBundleShortVersionString: "\$(MARKETING_VERSION)"
        CFBundleVersion: "\$(CURRENT_PROJECT_VERSION)"
        MyappAppGroup: "$GROUP_ID"
        NSExtension:
          NSExtensionPointIdentifier: com.apple.widgetkit-extension
    entitlements:
      path: MyappWidget.entitlements
      properties:
        com.apple.security.application-groups:
          - "$GROUP_ID"
    settings:
      base:
        PRODUCT_NAME: MyappWidget
        PRODUCT_BUNDLE_IDENTIFIER: $BUNDLE_ID.widget
        MARKETING_VERSION: "$VERSION"
        CURRENT_PROJECT_VERSION: "$BUILD"
        TARGETED_DEVICE_FAMILY: "1,2"
        IPHONEOS_DEPLOYMENT_TARGET: "17.0"
        SWIFT_VERSION: "5.0"
        GENERATE_INFOPLIST_FILE: NO
        CODE_SIGN_STYLE: Automatic
        SKIP_INSTALL: YES
        APPLICATION_EXTENSION_API_ONLY: YES
$TEAM_LINE
$WIDGET_REQ_LINE
YAML


if [ "${MYAPP_UITESTS:-}" = 1 ]; then
  cp -R "$ROOT/AppUITests" "$OUT/AppUITests"
  cat >> "$OUT/project.yml" <<YAML
  MyappUITests:
    type: bundle.ui-testing
    platform: iOS
    deploymentTarget: "17.0"
    sources:
      - path: AppUITests
    dependencies:
      - target: Myapp
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: $BUNDLE_ID.uitests
        TEST_TARGET_NAME: Myapp
        GENERATE_INFOPLIST_FILE: YES
        SWIFT_VERSION: "5.0"
        TARGETED_DEVICE_FAMILY: "1,2"
schemes:
  MyappUITests:
    build:
      targets:
        Myapp: all
        MyappUITests: [test]
    test:
      targets: [MyappUITests]
YAML
fi

echo "Wrote $OUT/project.yml"
echo "  core files: $(find "$OUT/Sources/Core" -name '*.swift' | wc -l | tr -d ' ')"
echo "  app files:  $(find "$OUT/Sources/App" -name '*.swift' | wc -l | tr -d ' ')"
if [ "$TRIAL" = 1 ]; then
  echo "  trial copy: $BUNDLE_ID, no widget, no App Group, no Apple Health"
else
  echo "  widget:     $(find "$OUT/Widget" -name '*.swift' | wc -l | tr -d ' ') files, $BUNDLE_ID.widget, $GROUP_ID"
fi
