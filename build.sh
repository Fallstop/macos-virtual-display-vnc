#!/usr/bin/env bash
# Build VirtualVNC.app: a SwiftUI front-end that creates an off-screen virtual
# display in-process and serves it over VNC via an embedded, patched macVNC.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$ROOT/VirtualVNC.app"
MACVNC_BIN="$ROOT/third_party/macVNC/build/macVNC.app/Contents/MacOS/macVNC"

# 1. Build the patched macVNC (-displayid / -rfbport / -passwd) if needed.
if [[ ! -x "$MACVNC_BIN" ]]; then
  echo ">> Building macVNC"
  PREFIX="$(brew --prefix libvncserver)"
  cmake -S "$ROOT/third_party/macVNC" -B "$ROOT/third_party/macVNC/build" \
    -DCMAKE_PREFIX_PATH="$PREFIX" -DCMAKE_BUILD_TYPE=Release >/dev/null
  cmake --build "$ROOT/third_party/macVNC/build" >/dev/null
fi

# 2. Assemble the .app skeleton.
echo ">> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>VirtualVNC</string>
  <key>CFBundleDisplayName</key><string>Virtual Display VNC</string>
  <key>CFBundleIdentifier</key><string>nz.watchful.VirtualVNC</string>
  <key>CFBundleExecutable</key><string>VirtualVNC</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

# 3. Compile the Objective-C virtual-display class (ARC) then the SwiftUI app.
echo ">> Compiling Swift + Objective-C"
SDK="$(xcrun --show-sdk-path)"
mkdir -p "$ROOT/.build"
clang -fobjc-arc -O2 -isysroot "$SDK" -target arm64-apple-macos13.0 \
  -c "$ROOT/app/VirtualDisplay.m" -o "$ROOT/.build/VirtualDisplay.o"
swiftc -O -parse-as-library \
  -sdk "$SDK" -target arm64-apple-macos13.0 \
  -import-objc-header "$ROOT/app/Bridging.h" \
  "$ROOT/app/App.swift" "$ROOT/.build/VirtualDisplay.o" \
  -framework SwiftUI -framework AppKit -framework Foundation -framework CoreGraphics \
  -o "$APP/Contents/MacOS/VirtualVNC"

# 4. Embed the patched macVNC.app so the front-end can spawn it.
echo ">> Embedding macVNC"
cp -R "$ROOT/third_party/macVNC/build/macVNC.app" "$APP/Contents/Resources/macVNC.app"

# 5. Sign. A stable local identity keeps TCC grants (Accessibility / Screen
#    Recording) valid across rebuilds; ad-hoc signing changes the code hash every
#    build and silently invalidates them. Run ./make-signing-identity.sh once.
SIGN_ID="VirtualVNC Local Signing"
if security find-certificate -c "$SIGN_ID" >/dev/null 2>&1; then
  echo ">> Signing with stable identity: $SIGN_ID"
  codesign --force --deep --sign "$SIGN_ID" "$APP"
else
  echo ">> Signing ad-hoc - run ./make-signing-identity.sh so permission grants survive rebuilds"
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "   (codesign warning ignored)"
fi

echo ">> Done: $APP"
echo "   Launch with: open '$APP'"
