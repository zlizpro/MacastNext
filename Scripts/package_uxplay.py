#!/usr/bin/env python3
"""Package UxPlay (AirPlay server) + trimmed GStreamer runtime as an optional helper app.

usage: package_uxplay.py [out.app]   (default: dist/UxPlay.app)

Produces a self-contained `UxPlay.app` (LSUIElement): uxplay + 29 GStreamer plugins +
gst-plugin-scanner + Homebrew dylib closure, install names rewritten to @loader_path.
It is shipped as a separate optional download (UxPlay-1.73.7-macOS-arm64.zip), NOT bundled
in Macast Next — the app installs it on demand into ~/Library/Application Support/MacastNext/.

Env: UXPLAY_SRC (default ~/dev/uxplay-src/uxplay)
     GST_PREFIX (default: /opt/homebrew/opt/gstreamer)
"""
import glob
import os
import shutil
import subprocess
import sys

# GStreamer plugins UxPlay needs for AirPlay mirror/audio (+ HLS playbin for YouTube):
# appsrc/queue(h264parse/vtdec|avdec_h264, avdec_aac/alac)/videoconvert/videoscale/glimagesink|osxvideosink
# audio: audioconvert/audioresample/osxaudio ; HLS: playbin(playback)+soup+hls+isomp4+mpegtsdemux.
PLUGINS = [
    "libgstapp", "libgstapplemedia", "libgstaudioconvert", "libgstaudioparsers",
    "libgstaudioresample", "libgstautodetect", "libgstcoreelements", "libgsthls",
    "libgstid3demux", "libgstimagefreeze", "libgstisomp4", "libgstjpeg", "libgstlevel", "libgstlibav",
    "libgstmpegtsdemux", "libgstopengl", "libgstosxaudio", "libgstosxvideosink",
    "libgstpango", "libgstplayback", "libgstsoup", "libgsttypefindfunctions",
    "libgstvideoparsersbad", "libgstvideoconvertscale", "libgstvolume",
    # optional extras (only if present):
    "libgstrtp", "libgstrtpmanager", "libgstmatroska", "libgstaudiotestsrc",
    "libgstvideotestsrc",
]

def run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)

def otool_deps(path):
    out = run(["otool", "-L", path]).stdout.splitlines()[1:]
    deps = []
    for line in out:
        p = line.strip().split(" (")[0].strip()
        if p:
            deps.append(p)
    return deps

def gst_lib():
    g = os.environ.get("GST_PREFIX")
    if not g:
        r = run(["brew", "--prefix", "gstreamer"])
        g = r.stdout.strip() if r.returncode == 0 and r.stdout.strip() else "/opt/homebrew/opt/gstreamer"
    return os.path.join(os.path.realpath(g), "lib")


def resolve(dep, origin_dir):
    if dep.startswith(("/usr/lib", "/System")):
        return None
    if dep.startswith("@loader_path/"):
        cand = os.path.normpath(os.path.join(origin_dir, dep[len("@loader_path/"):]))
        return os.path.realpath(cand) if os.path.exists(cand) else None
    if dep.startswith("@rpath/"):
        base = dep[len("@rpath/"):]
        for d in ("/opt/homebrew/lib", gst_lib()):
            c = os.path.join(d, base)
            if os.path.exists(c):
                return os.path.realpath(c)
        g = glob.glob("/opt/homebrew/opt/*/lib/" + base)
        return os.path.realpath(g[0]) if g else None
    if dep.startswith("@"):
        return None
    return os.path.realpath(dep) if os.path.exists(dep) else None

def main():
    app = sys.argv[1] if len(sys.argv) > 1 else "dist/UxPlay.app"
    uxplay = os.environ.get("UXPLAY_SRC", os.path.expanduser("~/dev/uxplay-src/uxplay"))
    if not os.path.isfile(uxplay):
        print(f"package_uxplay: uxplay not found at {uxplay} — skipping AirPlay bundling")
        return 0
    gst = os.environ.get("GST_PREFIX")
    if not gst:
        r = run(["brew", "--prefix", "gstreamer"])
        gst = r.stdout.strip() if r.returncode == 0 and r.stdout.strip() else "/opt/homebrew/opt/gstreamer"
    gst = os.path.realpath(gst)
    plugdir = None
    for cand in (os.path.join(gst, "lib/gstreamer-1.0"),
                 os.path.join(gst, "Cellar", "gstreamer", "lib/gstreamer-1.0")):
        if os.path.isdir(cand):
            plugdir = cand
            break
    if plugdir is None:
        print(f"package_uxplay: gstreamer plugins not found under {gst} — skipping AirPlay bundling")
        return 0
    scanner = None
    for cand in (os.path.join(gst, "libexec/gstreamer-1.0/gst-plugin-scanner"),):
        if os.path.isfile(cand):
            scanner = cand
            break
    if not scanner:
        g2 = glob.glob(os.path.join(gst, "**/gst-plugin-scanner"), recursive=True)
        scanner = g2[0] if g2 else None

    if os.path.exists(app):
        shutil.rmtree(app)
    res = os.path.join(app, "Contents/Resources")
    bin_dir = os.path.join(res, "bin")
    plg_out = os.path.join(res, "gstreamer-1.0")
    fw = os.path.join(app, "Contents/Frameworks")
    uxmacos = os.path.join(app, "Contents/MacOS")
    for d in (bin_dir, plg_out, fw, uxmacos):
        os.makedirs(d, exist_ok=True)

    # ---- what goes where ---------------------------------------------------------------
    plugins = []
    for name in PLUGINS:
        p = os.path.join(plugdir, name + ".dylib")
        if os.path.isfile(p):
            plugins.append(os.path.realpath(p))

    # BFS dylib closure of (uxplay, scanner, plugins) → Frameworks/
    def deps_for(root):
        out = []
        for dep in otool_deps(root):
            r = resolve(dep, os.path.dirname(root))
            if r:
                out.append((dep, r))
        return out

    closure = {}   # basename -> (real_path)
    originals = {} # real_path -> [original dep strings]
    queue = []
    for r in [uxplay] + ([scanner] if scanner else []) + plugins:
        for dep, real in deps_for(r):
            if os.path.basename(real) not in closure:
                closure[os.path.basename(real)] = real
                queue.append(real)
    while queue:
        f = queue.pop()
        for dep, real in deps_for(f):
            b = os.path.basename(real)
            if b not in closure:
                closure[b] = real
                queue.append(real)

    # ---- copy --------------------------------------------------------------------------
    copied_fw = 0
    for base, real in closure.items():
        dst = os.path.join(fw, base)
        if os.path.exists(dst):
            continue
        shutil.copy2(real, dst)
        copied_fw += 1

    def rewrite_deps(path, origin_for_change):
        """Change every Homebrew dep reference of `path` to a @loader_path form."""
        for dep in otool_deps(path):
            real = resolve(dep, os.path.dirname(origin_for_change))
            if not real:
                continue
            base = os.path.basename(real)
            target = os.path.join(fw, base)
            if not os.path.isfile(target):
                continue
            new = "@loader_path/" + os.path.relpath(target, os.path.dirname(path))
            if dep == new:
                continue
            run(["install_name_tool", "-change", dep, new, path])

    # frameworks dylibs: id + deps → @loader_path/<base>
    for base in closure:
        dst = os.path.join(fw, base)
        if not os.path.exists(dst):
            continue
        run(["install_name_tool", "-id", "@loader_path/" + base, dst])
        rewrite_deps(dst, dst)
        run(["codesign", "--force", "--sign", "-", dst])

    # Info.plist: LSUIElement helper app (no Dock icon — uxplay also sets the accessory
    # activation policy in code; the plist keeps it out of the Dock even before that kicks in)
    with open(os.path.join(app, "Contents/Info.plist"), "w") as f:
        f.write("""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>uxplay</string>
    <key>CFBundleIdentifier</key><string>com.zliz.macastnext.uxplay</string>
    <key>CFBundleName</key><string>UxPlay</string>
    <key>CFBundleDisplayName</key><string>UxPlay</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleShortVersionString</key><string>1.73.7</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
""")
    with open(os.path.join(app, "Contents/PkgInfo"), "w") as f:
        f.write("APPL????")
    for src, dst in ([(uxplay, os.path.join(uxmacos, "uxplay"))] +
                     ([(scanner, os.path.join(bin_dir, "gst-plugin-scanner"))] if scanner else [])):
        shutil.copy2(src, dst)
        os.chmod(dst, 0o755)
        rewrite_deps(dst, src)
        run(["codesign", "--force", "--sign", "-", dst])
    run(["codesign", "--force", "--sign", "-", "--deep", app])

    # plugins
    for p in plugins:
        dst = os.path.join(plg_out, os.path.basename(p))
        shutil.copy2(p, dst)
        rewrite_deps(dst, p)
        run(["codesign", "--force", "--sign", "-", dst])

    mb = sum(os.path.getsize(os.path.join(fw, b)) for b in closure if os.path.exists(os.path.join(fw, b))) / 1e6
    print(f"packaged {app}: uxplay + gst-plugin-scanner + {len(plugins)} plugins, "
          f"{len(closure)} dylibs in Frameworks (~{mb:.0f} MB)")
    return 0

if __name__ == "__main__":
    sys.exit(main())
