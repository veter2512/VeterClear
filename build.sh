#!/bin/bash
set -eu
mkdir -p build modules
app=build/VeterClear.app/Contents
mkdir -p "$app/MacOS"
mkdir -p "$app/Resources"
cp Veter.icns "$app/Resources/"
cp Info.plist "$app/"
for arch in arm64 x86_64; do
swiftc -module-cache-path modules -target "$arch-apple-macosx12.0" Scan.swift Web.swift App.swift -o "build/$arch"
done
lipo -create build/arm64 build/x86_64 -output "$app/MacOS/VeterClear"
codesign --force --sign - build/VeterClear.app
codesign --verify --strict build/VeterClear.app
