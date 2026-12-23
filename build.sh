#!/bin/zsh
# Builds EdPrintScreen.app for Apple silicon, tuned for M5.
#   ./build.sh           build into build/
#   ./build.sh install   build and copy to /Applications
#   TARGET_CPU=apple-m1 ./build.sh   build for older Apple silicon
set -euo pipefail
cd "${0:A:h}"
APP=build/EdPrintScreen.app
ICON=build/AppIcon.icns
rm -rf $APP && mkdir -p $APP/Contents/{MacOS,Resources}

swiftc -O -wmo -swift-version 5 -target arm64-apple-macos15.0 \
  -Xfrontend -target-cpu -Xfrontend ${TARGET_CPU:-apple-m5} \
  Sources/*.swift -o $APP/Contents/MacOS/EdPrintScreen &
app_job=$!
if [[ ! -f $ICON || Resources/makeicon.swift -nt $ICON ]]; then
  swiftc Resources/makeicon.swift -o build/makeicon
  build/makeicon build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o $ICON
fi
wait $app_job

cp $ICON $APP/Contents/Resources/
cp Resources/Info.plist $APP/Contents/
codesign --force --options runtime -s - $APP
codesign --verify --strict $APP
lipo -archs $APP/Contents/MacOS/EdPrintScreen
if [[ "${1:-}" == install ]]; then
  pkill -x EdPrintScreen || true
  rm -rf /Applications/EdPrintScreen.app
  ditto $APP /Applications/EdPrintScreen.app
  echo "Installed /Applications/EdPrintScreen.app"
fi
