# Macast Next (幕投)

[简体中文](README.md) | **English**

A native Swift macOS menu-bar **DLNA / Google Cast receiver**: cast videos, music and photos from your phone or tablet to your Mac. It is a Swift rewrite of [Macast](https://github.com/xfangfang/Macast) — pure Swift (only Foundation / Darwin), with built-in libmpv playback.

## Features

- **DLNA / UPnP receiver**: AVTransport / RenderingControl / ConnectionManager (SOAP control + GENA events + SSDP discovery). Video and photo casting from phone apps can discover and cast directly to `Macast Next(your Mac)`
- **Google Cast**: optional (bundled cast-receiver)
- **Bilibili NVA**: optional; receives casts from the Bilibili TV app, with danmaku, quality switching and auto-play-next
- **AirPlay**: screen mirroring and audio from iPhone / iPad / Mac — on macOS 12+ you can use the system's built-in "AirPlay Receiver"; an **optional UxPlay component** is also available (one-click install in Settings → Protocols, downloaded separately and not bundled into the app)
- **Messaging & file sharing**: two-way — a text message from a phone's LocalSend or another Macast Next pops up a "Macast Next · Messages" window; the bottom bar can **send back** to the other side: pick a LAN LocalSend device in "Send to", type a message, or use **"Send Files…"** to send multiple files (with progress; works between two Macast Next apps or with a phone); the web upload page also has a "Send a message to the computer" box
- **File transfer**: phone → computer. **LocalSend-compatible receiver** (port 53317; the LocalSend app on your phone discovers "Macast Next" directly) + **web upload** (open `http://<computer-ip>:<port>/files` in the phone browser, no app needed). Files are saved to `~/Downloads/幕投/` (toggle "File Transfer (LocalSend)" in Settings → Protocols or in the menu-bar panel)
- **Players**: embedded MPV (libmpv) · external mpv · IINA · system browser · live channel list
- **Photos**: native image view (EXIF auto-rotation, HEIC support, instant switching); viewed photos are cached, with Previous / Next / auto slideshow
- **Audio**: DLNA music and AirPlay audio share one "audio window" — artwork, title, artist / album, progress; played tracks are cached, with Previous / Next; artwork is read from embedded images / metadata
- **Adaptive windows**: photo and video windows scale to the content size and follow the "Window Size" / "Window Position" settings
- **Live channels**: editable M3U8 channel list; pick a channel right from the menu-bar panel
- **URL request headers**: supports `url##|Referer=http%3A%2F%2F…&User-Agent=…` (Bolan-IINA syntax)
- **Others**: Settings center (General / Playback / Live / Protocols / About), web advanced settings (`http://127.0.0.1:<port>/`), system notifications, automatic update check, headless CLI mode (`--cli`), bilingual (Chinese / English) UI

## Download & Install

Download from [Releases](https://github.com/zlizpro/MacastNext/releases/latest):

- **Apple Silicon**: `MacastNext-<version>-macOS-arm64.zip` / `.dmg` — requires macOS 14 or later
- **Intel (x86_64)**: `MacastNext-<version>-macOS-x86_64.zip` / `.dmg` — requires macOS 15 or later; DLNA / embedded and external mpv / NVA / LocalSend files+messages / live channels are available; no Google Cast receiver, and AirPlay uses the system's built-in "AirPlay Receiver"
- Install: unzip the zip or open the dmg, drag **Macast Next.app** (shown as "幕投" on Chinese systems) into Applications, then launch it — look for the icon in the menu bar
- Signing: builds are ad-hoc signed (not notarized by Apple). If macOS says the developer cannot be verified on first launch, **right-click → Open**, or run:
  ```bash
  xattr -dr com.apple.quarantine "/Applications/Macast Next.app"
  ```

## Usage

- **Phone casting**: connect your phone and Mac to the same Wi-Fi, then choose `Macast Next(your Mac)` (`幕投(your Mac)` on Chinese systems) in the cast list of a video / gallery app
- **Live channels**: edit the M3U8 channel list in Settings → Live and save (`#EXTINF:-1,Channel name` on one line, playback URL on the next); set "Player" to "Live List" and pick a channel from the "Live Channel" dropdown in the menu-bar panel
- **Photo slideshow**: after casting a few photos, use Previous / Next / Auto Slideshow at the bottom of the player window (or in the menu-bar panel); adjust the interval in Settings → Playback → Slideshow interval
- **Settings & data**: menu-bar icon → Settings; data directory `~/Library/Application Support/MacastNext/`, logs `~/Library/Logs/MacastNext.log`
- **Command line**: `"/Applications/Macast Next.app/Contents/MacOS/MacastNext" --version` / `--help` / `--cli` (headless mode)
- **Receiving files**: enable "File Transfer (LocalSend)" in Settings → Protocols or in the menu-bar panel; send from the LocalSend app on your phone (it shows up as `Macast Next(your Mac)`), or open `http://<computer-ip>:<port>/files` in the phone browser and pick files to upload; received files land in `~/Downloads/幕投/`

## Build from Source

Requirements: macOS 14+, Swift 6 toolchain (Xcode 16+), and `mpv` from Homebrew (provides libmpv).

```bash
./Scripts/make_app.sh          # build build/Macast Next.app
./Scripts/make_app.sh --run    # build and launch
```

`make_app.sh` bundles libmpv and its dependent dylibs, mpv.app and cast-receiver into the `.app` and ad-hoc signs it. `Scripts/` also contains mock clients for regression testing (`sim_client.py`, `nva_client.py`, `align_client.py`) and a media test server (`media_server.py`).

## Changelog

See [CHANGELOG.md](CHANGELOG.md) (Chinese) and [Releases](https://github.com/zlizpro/MacastNext/releases) for per-version notes.

## License

[GPLv3](LICENSE).

Macast Next (幕投) is a Swift rewrite of [Macast](https://github.com/xfangfang/Macast) (xfangfang, GPLv3); playback is powered by [mpv](https://mpv.io/); Google Cast receiving uses Macast's `cast-receiver`; AirPlay receiving uses [UxPlay](https://github.com/FDH2/UxPlay) (GPLv3) + [GStreamer](https://gstreamer.freedesktop.org/) (LGPL); the DLNA / UPnP description files are written clean-room from the specifications.
