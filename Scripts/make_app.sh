#!/bin/zsh
# Build 幕投 / Macast Next into a self-contained .app bundle (arm64) and ad-hoc sign it.
#   - bundles AppIcon.icns, cast-receiver (Google Cast receiver), mpv.app (external mpv engine)
#   - bundles libmpv + all Homebrew dylib dependencies into Contents/Frameworks with @rpath
# Usage: Scripts/make_app.sh [--run]
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/Macast Next.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp ".build/release/MacastNext" "$APP/Contents/MacOS/MacastNext"
cp "Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# cast-receiver (Go, Google Cast v2 receiver) — spawned when 协议 → Google Cast is on
if [[ -f "Assets/cast-receiver" ]]; then
  mkdir -p "$APP/Contents/Resources/bin"
  cp "Assets/cast-receiver" "$APP/Contents/Resources/bin/cast-receiver"
  chmod +x "$APP/Contents/Resources/bin/cast-receiver"
fi

# External mpv engine: self-contained mpv.app (~110 MB). Prefer a vendored copy, else
# take it from the installed Macast.app.
if [[ -d "Assets/mpv.app" ]]; then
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
if [[ -f "$LIBMPV_SRC" ]]; then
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

# AirPlay sidecar: uxplay + trimmed GStreamer runtime → Resources/{bin,gstreamer-1.0} + Frameworks
/usr/bin/python3 Scripts/bundle_uxplay.py "$APP" || echo "warning: uxplay bundling skipped"

cat > "$APP/Contents/Info.plist" <<'PLIST'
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
    <key>CFBundleShortVersionString</key><string>0.3.3</string>
    <key>CFBundleVersion</key><string>7</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSLocalNetworkUsageDescription</key><string>幕投 / Macast Next uses the local network to be discovered by phones and to receive DLNA / Cast / AirPlay casting (SSDP).</string>
</dict>
</plist>
PLIST

# localized display name: 幕投 on Chinese systems, Macast Next otherwise
mkdir -p "$APP/Contents/Resources/zh-Hans.lproj" "$APP/Contents/Resources/en.lproj"
printf 'CFBundleDisplayName = "幕投";\nCFBundleName = "幕投";\n' > "$APP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings"
printf 'CFBundleDisplayName = "Macast Next";\nCFBundleName = "Macast Next";\n' > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"

codesign --force --sign - --identifier com.zliz.macastnext "$APP"
codesign --verify --strict "$APP" && echo "codesign ok"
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
