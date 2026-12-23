#!/usr/bin/env python3
"""Build the libmpv Frameworks closure from IINA's bundled (universal) libmpv + dylibs
(IINA.app/Contents/Frameworks), thinned to one architecture.

Usage: make_x86_frameworks.py [x86_64|arm64]      (default x86_64)
Output: Assets/<arch>/Frameworks/*.dylib (thin <arch>, install names @loader_path/…, ad-hoc signed).

The thin slices keep IINA's older deployment target (minos 11.0), unlike Homebrew's bottle
built for the current macOS — that is what lets the app run on the macOS version it claims.
"""
import os, subprocess, shutil, sys

IINA_FW = "/Applications/IINA.app/Contents/Frameworks"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ARCH = sys.argv[1] if len(sys.argv) > 1 else "x86_64"
OUT = os.path.join(ROOT, "Assets", ARCH, "Frameworks")

def otool_deps(path):
    out = subprocess.run(["otool", "-L", path], capture_output=True, text=True).stdout
    deps = []
    for line in out.splitlines()[1:]:
        line = line.strip()
        if not line: continue
        deps.append(line.split(" (compatibility")[0].strip())
    return deps

def run(*a):
    return subprocess.run(a, capture_output=True, text=True)

def main():
    if not os.path.isdir(IINA_FW):
        print("IINA Frameworks not found:", IINA_FW); return 1
    os.makedirs(OUT, exist_ok=True)
    queue = ["libmpv.2.dylib"]
    seen = set(queue)
    missing = []
    i = 0
    while i < len(queue):
        name = queue[i]; i += 1
        src = os.path.join(IINA_FW, name)
        dst = os.path.join(OUT, name)
        if not os.path.exists(dst):
            r = run("lipo", "-thin", ARCH, src, "-output", dst)
            if r.returncode != 0:
                print("thin failed:", name, r.stderr.strip()[:200]); return 1
        deps = otool_deps(dst)
        for dep in deps:
            if dep.startswith("@rpath/"):
                base = dep[len("@rpath/"):]
            elif dep.startswith("@loader_path/"):
                base = dep[len("@loader_path/"):]
            elif dep.startswith("/usr/lib/") or dep.startswith("/System/"):
                continue
            else:
                print("skip non-rpath dep:", name, "->", dep)
                continue
            if base in seen: continue
            if not os.path.exists(os.path.join(IINA_FW, base)):
                missing.append((name, dep)); continue
            seen.add(base); queue.append(base)
    for name in queue:
        dst = os.path.join(OUT, name)
        run("install_name_tool", "-id", "@loader_path/" + name, dst)
        for dep in otool_deps(dst):
            if dep.startswith("@rpath/") or dep.startswith("@loader_path/"):
                base = dep.split("/", 1)[1]
                run("install_name_tool", "-change", dep, "@loader_path/" + base, dst)
        run("codesign", "--force", "--sign", "-", dst)
    print(f"{ARCH} Frameworks:", len(queue), "dylibs ->", OUT)
    if missing: print("MISSING:", missing[:10])
    # linker stub dir (-L<dir> -lmpv): same layout as Assets/x86_64/lib
    libdir = os.path.join(ROOT, "Assets", ARCH, "lib")
    os.makedirs(libdir, exist_ok=True)
    for link, target in (("libmpv.2.dylib", "../Frameworks/libmpv.2.dylib"),
                         ("libmpv.dylib", "libmpv.2.dylib")):
        p = os.path.join(libdir, link)
        if os.path.islink(p) or os.path.exists(p):
            os.remove(p)
        os.symlink(target, p)
    return 0

if __name__ == "__main__":
    sys.exit(main())
