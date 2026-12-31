#!/bin/sh
# Builds dist/Stretch.app and dist/Stretch.zip (needs Xcode Command Line Tools)
set -e
cd "$(dirname "$0")"
A=dist/Stretch.app/Contents
mkdir -p $A/MacOS $A/Resources
cp Info.plist $A/Info.plist
cp icon.icns $A/Resources/icon.icns
clang -fobjc-arc -O2 -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
  -framework Cocoa -framework Carbon -framework CoreGraphics -framework ScreenCaptureKit \
  -framework QuartzCore -framework CoreMedia -framework CoreVideo -framework IOSurface \
  -Wl,-undefined,dynamic_lookup main.m -o $A/MacOS/Stretch
strip -x $A/MacOS/Stretch
codesign -s - -f dist/Stretch.app
ditto -c -k --keepParent dist/Stretch.app dist/Stretch.zip
