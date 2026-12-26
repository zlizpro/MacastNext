#!/bin/zsh
# Build 幕投 / Macast Next into a self-contained .app bundle and ad-hoc sign it.
#   ARCH=arm64 (default) → build/Macast Next.app (Apple Silicon; run natively)
#   ARCH=x86_64          → build-x86/Macast Next.app (Intel; cross-compiled from an Apple Silicon host,
#                          runs on Apple Silicon only under Rosetta)
#   - bundles AppIcon.icns, cast-receiver (Google Cast receiver — arm64 builds only), mpv.app (external mpv)
#   - bundles libmpv + its dylib dependencies into Contents/Frameworks with @rpath
# Usage: Scripts/make_app.sh [--run]        (optionally: ARCH=x86_64 Scripts/make_app.sh)
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH="${ARCH:-arm64}"
SIGN_ID="${SIGN_ID:-Macast Next Signing}"
if [[ "$ARCH" == "x86_64" ]]; then
  BUILD_OUT="build-x86"
  BIN=".build/release/MacastNext"
  MACAST_MPV_LIBDIR="$(pwd)/Assets/x86_64/lib" swift build -c release --triple x86_64-apple-macosx14.0
  LSMIN="15.0"   # official Intel mpv build requires macOS 15+
else
  ARCH="arm64"
  BUILD_OUT="build"
  BIN=".build/release/MacastNext"
  LSMIN="14.0"
  # the IINA-derived libmpv closure is not committed (Assets/arm64 is gitignored like the x86
  # one) → regenerate it on demand when IINA is installed
  if [[ ! -d "Assets/arm64/lib" && -d "/Applications/IINA.app/Contents/Frameworks" ]]; then
    python3 Scripts/make_x86_frameworks.py arm64 || echo "warning: arm64 libmpv closure generation failed (falling back to Homebrew libmpv)"
  fi
  if [[ -d "Assets/arm64/lib" ]]; then
    # link against the IINA-derived closure (minos 11.0) instead of Homebrew's bottle, which is
    # built for the current macOS and triggers the ld "built for newer version" warning
    MACAST_MPV_LIBDIR="$(pwd)/Assets/arm64/lib" swift build -c release
  else
    swift build -c release
  fi
fi

APP="$BUILD_OUT/Macast Next.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/MacastNext"
cp "Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# cast-receiver (Go, Google Cast v2 receiver) — spawned when 协议 → Google Cast is on.
# x86_64 builds have no cast-receiver binary (patched Go source is unavailable) → Cast is disabled there.
CAST_BIN="Assets/cast-receiver"
if [[ "$ARCH" == "x86_64" ]]; then CAST_BIN="Assets/x86_64/cast-receiver"; fi
if [[ -f "$CAST_BIN" ]]; then
  mkdir -p "$APP/Contents/Resources/bin"
  cp "$CAST_BIN" "$APP/Contents/Resources/bin/cast-receiver"
  chmod +x "$APP/Contents/Resources/bin/cast-receiver"
fi

# External mpv engine: self-contained mpv.app (~110 MB). Prefer a vendored copy, else
# take it from the installed Macast.app.
if [[ "$ARCH" == "x86_64" ]]; then
  if [[ -d "Assets/x86_64/mpv.app" ]]; then
    cp -R "Assets/x86_64/mpv.app" "$APP/Contents/Resources/mpv.app"
  else
    echo "warning: Assets/x86_64/mpv.app not found (external mpv engine will fall back to PATH mpv)"
  fi
elif [[ -d "Assets/mpv.app" ]]; then
  cp -R "Assets/mpv.app" "$APP/Contents/Resources/mpv.app"
elif [[ -d "/Applications/Macast.app/Contents/Resources/mpv.app" ]]; then
  cp -R "/Applications/Macast.app/Contents/Resources/mpv.app" "$APP/Contents/Resources/mpv.app"
else
  echo "warning: mpv.app not found (external mpv engine will fall back to PATH mpv)"
fi

# ---- libmpv + Homebrew dependency dylibs → Contents/Frameworks --------------------------
FW="$APP/Contents/Frameworks"
LIBMPV_SRC="/opt/homebrew/opt/mpv/lib/libmpv.2.dylib"

# resolve a dylib basename to a Homebrew file (some dylibs reference each other via @rpath)
brew_find() {
  local base="$1" cand
  for cand in "/opt/homebrew/lib/$base" "/opt/homebrew/opt"/*/lib/"$base"; do
    [[ -f "$cand" ]] && { print -r -- "$cand"; return 0; }
  done
  cand="$(find /opt/homebrew/Cellar -maxdepth 6 -name "$base" 2>/dev/null | head -1)"
  print -r -- "$cand"
}
if [[ -d "Assets/$ARCH/Frameworks" ]]; then
  # per-arch prebuilt closure (thin slices of the universal libmpv from IINA, see
  # Scripts/make_x86_frameworks.py; IINA's dylibs target an older macOS than Homebrew's bottle),
  # install names already @loader_path/…
  cp "Assets/$ARCH/Frameworks"/*.dylib "$FW/"
  mpvdep=$(otool -L "$APP/Contents/MacOS/MacastNext" | awk '/libmpv/{print $1; exit}')
  if [[ -n "$mpvdep" && "$mpvdep" != "@rpath/libmpv.2.dylib" ]]; then
    install_name_tool -change "$mpvdep" "@rpath/libmpv.2.dylib" "$APP/Contents/MacOS/MacastNext"
  fi
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/MacastNext" 2>/dev/null || true
  echo "bundled $ARCH libmpv + $(ls "$FW" | wc -l | tr -d ' ') dylibs → Frameworks"
elif [[ -f "$LIBMPV_SRC" ]]; then
  cp "$LIBMPV_SRC" "$FW/libmpv.2.dylib"
  typeset -a queue
  queue=(libmpv.2.dylib)
  typeset -i qi=1
  while (( qi <= ${#queue} )); do
    name="${queue[$qi]}"
    qi=$((qi+1))
    file="$FW/$name"
    for dep in $(otool -L "$file" | tail -n +2 | awk '{print $1}'); do
      case "$dep" in
        /opt/homebrew/*) base="${dep:t}"; src="$dep" ;;
        @rpath/*) base="${dep#@rpath/}"; src="" ;;
        *) continue ;;
      esac
      [[ "$base" == "$name" ]] && continue
      if [[ ! -f "$FW/$base" ]]; then
        [[ -z "$src" || ! -f "$src" ]] && src="$(brew_find "$base")"
        if [[ -z "$src" || ! -f "$src" ]]; then
          echo "warning: cannot resolve dep $dep (from $name)"
          continue
        fi
        cp "$src" "$FW/$base"
        queue+=("$base")
      fi
    done
  done
  # rewrite install names / references to @loader_path and re-sign (ad-hoc) every dylib
  for f in "$FW"/*.dylib; do
    install_name_tool -id "@loader_path/${f:t}" "$f" 2>/dev/null || true
    for dep in $(otool -L "$f" | tail -n +2 | awk '{print $1}'); do
      case "$dep" in
        /opt/homebrew/*|@rpath/*) install_name_tool -change "$dep" "@loader_path/${dep:t}" "$f" 2>/dev/null || true ;;
      esac
    done
    codesign --force --sign - "$f" >/dev/null 2>&1 || true
  done
  # main binary: point at @rpath/libmpv.2.dylib + add rpath to Frameworks
  mpvdep=$(otool -L "$APP/Contents/MacOS/MacastNext" | awk '/libmpv/{print $1; exit}')
  if [[ -n "$mpvdep" && "$mpvdep" != @* ]]; then
    install_name_tool -change "$mpvdep" "@rpath/libmpv.2.dylib" "$APP/Contents/MacOS/MacastNext"
  fi
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/MacastNext" 2>/dev/null || true
  echo "bundled libmpv + $(ls "$FW" | wc -l | tr -d ' ') dylibs → Frameworks"
else
  echo "warning: libmpv not found at $LIBMPV_SRC (embedded MPV engine will not load)"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleIdentifier</key><string>com.zliz.macastnext</string>
    <key>CFBundleName</key><string>Macast Next</string>
    <key>CFBundleDisplayName</key><string>Macast Next</string>
    <key>CFBundleExecutable</key><string>MacastNext</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.8.11</string>
    <key>CFBundleVersion</key><string>29</string>
    <key>LSMinimumSystemVersion</key><string>${LSMIN}</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSLocalNetworkUsageDescription</key><string>幕投 / Macast Next uses the local network to be discovered by phones and to receive DLNA / Cast / AirPlay casting (SSDP).</string>
    <key>NSBonjourServices</key><array><string>_guoduo._tcp</string></array>
    <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
    <key>SUEnableAutomaticChecks</key><true/>
    <key>SUScheduledCheckInterval</key><integer>86400</integer>
    <key>SUFeedURL</key><string>https://zlizpro.github.io/MacastNext/appcast-${ARCH}.xml</string>
    <key>SUPublicEDKey</key><string>NtLlZgWYxNLhbpAHtUjGX0xya/YKUdsUvtA0+aOQtE0=</string>
</dict>
</plist>
PLIST

# localized display name: 幕投 on Chinese systems, Macast Next otherwise
mkdir -p "$APP/Contents/Resources/zh-Hans.lproj" "$APP/Contents/Resources/en.lproj"
printf 'CFBundleDisplayName = "幕投";\nCFBundleName = "幕投";\n' > "$APP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings"
printf 'CFBundleDisplayName = "Macast Next";\nCFBundleName = "Macast Next";\n' > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"

# ---- Sparkle 2 (auto-update) ---------------------------------------------------------
echo "==> embed Sparkle.framework"
FW_SRC="$(find "$PWD/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework" -maxdepth 2 -name 'Sparkle.framework' 2>/dev/null | head -1)"
if [[ -z "$FW_SRC" ]]; then
  echo "ERROR: Sparkle.framework not found (run: swift package resolve)" >&2
  exit 1
fi
ditto "$FW_SRC" "$APP/Contents/Frameworks/Sparkle.framework"
if ! otool -l "$APP/Contents/MacOS/MacastNext" | grep -q '@executable_path/../Frameworks'; then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/MacastNext"
fi

echo "==> codesign ($SIGN_ID)"
codesign --force --deep --sign "$SIGN_ID" --identifier com.zliz.macastnext "$APP"
codesign --verify --deep --strict "$APP" && echo "codesign ok"
echo "   签名: $(codesign -dvv "$APP" 2>&1 | grep -m1 '^Authority=' || echo '未找到')"
echo "built: $APP"

if [[ "${1:-}" == "--run" ]]; then
    # stop any previous instance (old & new bundle names), then launch through LaunchServices
    pkill -f "Macast Next.app/Contents/MacOS/MacastNext" 2>/dev/null || true
    pkill -f "Contents/MacOS/MacastSwift" 2>/dev/null || true      # legacy executable name (≤0.3.1)
    pkill -f "Macast V2.app/Contents/MacOS/MacastSwift" 2>/dev/null || true
    pkill -f "MacastSwift.app/Contents/MacOS/MacastSwift" 2>/dev/null || true
    pkill -f "macastnext-mpv" 2>/dev/null || true
    pkill -f "macastnext-iina" 2>/dev/null || true
    pkill -f "cast-receiver" 2>/dev/null || true
    sleep 0.6
    open "$APP"
    echo "launched via open: $(pgrep -fl 'Contents/MacOS/MacastNext' || echo 'NOT RUNNING')"
fi
