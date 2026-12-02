<p align="center">
  <img src="src/LayerPeek.App/Assets/AppIcon/app-icon.svg" alt="LayerPeek icon" width="112" height="112">
</p>

<h1 align="center">LayerPeek</h1>
<p align="center"><i>for Prusa printers</i></p>

<p align="center">
  <b>Watch your Prusa printers live, right from the system tray or the menu bar.</b><br>
  Real-time camera, print progress and notifications over your local network. No cloud, no account, no browser tab.
</p>

<p align="center">
  <a href="https://github.com/pfoltynek/LayerPeek/releases"><b>Download</b></a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#see-it-in-action">Screenshots</a> ·
  <a href="#features">Features</a> ·
  <a href="#experimental-features">Experimental</a> ·
  <a href="manuals/en/manual.md"><b>User manual</b></a> ·
  <a href="README.cz.md">Česky</a>
</p>

<p align="center">
  <a href="https://github.com/pfoltynek/LayerPeek/releases"><img src="https://img.shields.io/github/v/release/pfoltynek/LayerPeek?label=release" alt="Latest release"></a>
  <a href="https://github.com/pfoltynek/LayerPeek/actions/workflows/ci.yml?query=branch%3Adevelop"><img src="https://github.com/pfoltynek/LayerPeek/actions/workflows/ci.yml/badge.svg?branch=develop" alt="CI status (develop)"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--only-blue.svg" alt="License: GPL-3.0-only"></a>
  <img src="https://img.shields.io/badge/platform-Windows%2010%2F11%20%7C%20macOS%20(Apple%20Silicon)%20%7C%20Linux-0078D4.svg" alt="Platform: Windows 10/11 | macOS (Apple Silicon) | Linux">
  <img src="https://img.shields.io/badge/.NET-11%20Native%20AOT-512BD4.svg" alt=".NET 11 Native AOT">
  <a href="https://github.com/pfoltynek/LayerPeek/stargazers"><img src="https://img.shields.io/github/stars/pfoltynek/LayerPeek?style=social" alt="GitHub stars"></a>
</p>

<p align="center">
  <img src="docs/images/en/camera-window.jpg" alt="LayerPeek camera window during a print: live picture of a Prusa CORE One with widgets for the status, print name, remaining time and temperatures" width="860">
</p>

---

You start a 9-hour print and go back to work. Is the first layer sticking? Did the spool tangle? How long is left?
Normally you walk to the printer, or open a browser tab and keep reloading it.

**LayerPeek** puts the answer one glance away. The icon in the Windows notification area, the macOS menu bar or the system tray of your Linux desktop shows
the state and progress of every printer. A click opens a **live camera window** with the print progress, temperatures
and the finish time right on the picture. When something happens, a **system notification** tells you right away:
print finished, printer needs attention, error, printer offline.

It talks to your printers **directly over your local network** through PrusaLink, the API built into the printer
firmware. Your camera picture and print data stay on your network: no cloud service, no account, no telemetry.

> [!NOTE]
> This is an independent community project. It is **not** an official product of Prusa Research and is not affiliated
> with or endorsed by Prusa Research a.s. *Prusa*, *PrusaLink* and *Prusa Connect* are trademarks of their respective
> owners.

## What it's good for

- **Long prints.** Start a 9-hour print and forget about it. LayerPeek reminds you a few minutes before the end, tells
  you when the print is done and, if you want, when the printer has cooled down and can be switched off.
- **Keeping an eye on it while you work.** The mini preview sits in a corner of your screen, always on top, with the
  progress, time left and finish time below the picture. Spaghetti or a failed first layer? You see it immediately.
- **A print farm.** Add as many printers as you have. One icon shows the most important state, every printer has its
  own submenu, camera window and widget layout.
- **Peace of mind away from the desk.** Native notifications on Windows, macOS and Linux for finished, paused and stopped
  prints, errors, "needs attention" and printers going offline.
- **Privacy.** Everything happens on your local network. It works even when your internet is down, and the camera
  picture never goes through somebody else's server.

## Why you'll like it

- 🎥 **Live camera, not snapshots.** Real-time RTSP/H.264 stream from the Prusa Buddy3D camera (or any RTSP camera),
  decoded locally with FFmpeg.
- 📼 **Recordings when you need them.** Record a print, keep the last minutes like a dashcam and save them when
  something goes wrong, or take a timelapse ([experimental](#experimental-features)). Everything stays on your disk,
  within a size limit.
- 🕵️ **An extra pair of eyes.** Optional print failure detection ([experimental](#experimental-features)) watches the
  bed through the camera and warns you with a snapshot when a part vanishes or spaghetti appears. It runs locally,
  without any cloud.
- 🧩 **Widgets you arrange yourself. Status, times, temperatures with a chart, print name with the G-code preview
  and cool-down, each in three sizes, placed by drag and drop right in the camera window, per printer.
- 🔔 **You hear about it when it matters.** Native notifications on Windows, macOS and Linux, plus a reminder a few minutes
  before the print ends.
- 🖨️ **Your whole print farm in one icon.** One combined icon shows the most important state, and each printer has
  its own submenu.
- 🪶 **Tiny and quiet.** A single native executable (Native AOT), no .NET runtime to install, no main window, no
  background service. It just lives in the notification area on Windows, in the menu bar on macOS and in the system tray on Linux.
- 🔒 **Safe with your passwords.** Passwords go to the Windows Credential Manager, the macOS Keychain or the Linux keyring (Secret Service). The PrusaLink
  web interface opens already signed in, and your password is never handed to the browser.
- 🌍 **Speaks your language.** English, Czech, Slovak, German, Spanish, French, Italian and Polish.
- 💚 **Free and open source** under GPL-3.0. No ads, no subscription, no "pro" version.

## See it in action

### Widgets: your information, where you want it

The camera window shows the picture with **widget cards** on top. Pick which widgets each printer shows, choose a
size, **S**, **M** or **L**, and drag them to any of six places right in the camera window (**Edit layout**). A highlighted
card stands out with the accent colour, and the card opacity keeps the text readable on a bright picture.

<p align="center">
  <img src="docs/images/en/camera-layout-mode.jpg" alt="Layout mode of the camera window: widget cards in their zones and the size popover of the Temperatures widget with S, M and L" width="860">
</p>

The same widget in its three sizes, here the temperatures: S shows the values, M adds the chart of the last hour, L
the labels and the temperature range.

<p align="center">
  <img src="docs/images/en/widget-sizes.jpg" alt="The Temperatures widget in sizes S, M and L over the camera picture" width="860">
</p>

| Widget | Shows |
|---|---|
| **Status** | printer name, state and progress |
| **Times** | time left, when the print will be done, print time |
| **Temperatures** | nozzle and bed (actual / target) with a chart of the last 60 minutes |
| **Print name** | the file name without the slicer clutter, material, layer height, nozzle and the G-code preview |
| **Cool-down** | after the print: how far the nozzle and bed have cooled and when it is safe to switch off |

### Normal window or mini preview

The **normal window** is for a proper look: any size, any monitor, full screen with F11 (⌃⌘F on macOS). The **mini
preview** is for the rest of the day: a small window that stays on top of your other windows, with an info strip below
the picture (progress, time left, finish time) and two rows you can fold out, the print name and the temperature
chart. One click switches between them.

<p align="center">
  <img src="docs/images/en/camera-mini.jpg" alt="Mini preview with the info strip, the print name row and the temperature chart row" width="400">
</p>

### Recording, dashcam and timelapse

Record a print by hand or every print automatically, keep the last minutes of a print like a dashcam, or take a
timelapse. While the camera is recorded, the window shows a red **REC**; while a timelapse is taken, an amber **TL**
(also in the mini preview and in full screen).

<p align="center">
  <img src="docs/images/en/camera-recording.jpg" alt="Top of the camera window during a print with the TL and REC indicators in the top right corner" width="860">
</p>

What runs for which printer is set on its **Camera** sub-tab; the folder, the size limit, the dashcam and the
experimental features are on the **Recording** tab.

| Camera sub-tab of a printer | Recording tab |
|---|---|
| <img src="docs/images/en/settings-camera.png" alt="Settings, Camera sub-tab of the CORE One: Record prints automatically, Keep the last minutes (dashcam) and Take a timelapse of prints with the Experimental badge" width="420"> | <img src="docs/images/en/settings-recording.png" alt="Settings, Recording tab: the folder and size limit of the recordings, the dashcam, the timelapse and the print failure detection, the last two with the Experimental badge" width="420"> |

### Settings

Everything is set in one window: printers and cameras, widgets per printer, recording and print failure detection,
notifications, polling, language, start at sign-in and updates.

| Widgets | Printers |
|---|---|
| <img src="docs/images/en/settings-widgets.png" alt="Settings, Widgets tab: widgets of the CORE One, the cool-down thresholds and the card opacity" width="420"> | <img src="docs/images/en/settings-printers.png" alt="Settings, Printers tab with three printers and their pictures" width="420"> |

### Diagnostics

Temperatures, fans, speed, flow, Z height, firmware and a temperature chart of the last 30 minutes, 2 hours or 24
hours.

<p align="center">
  <img src="docs/images/en/diagnostics.png" alt="Diagnostics window of a CORE One with the temperature history of the print" width="620">
</p>

<sub>The screenshots are generated from the app itself (headless rendering of the real windows, a frame of a real
Buddy3D camera recording and simulated printer data), see [docs/readme-screenshots.md](docs/readme-screenshots.md)
(in Czech).</sub>

## Features

### In the notification area / menu bar

- The icon shows the printer state: idle, printing (the icon fills up as the print progresses), paused, finished,
  needs attention, error, offline. The tooltip shows the details: progress, time left and file name.
- The menu has a submenu for each printer: show or hide the camera, recording, dashcam and timelapse, open the
  diagnostics, open the PrusaLink web. While a printer's camera is recorded, the tooltip says **Recording**.

### Camera window

- Live RTSP stream with overlay widgets: status (name, state, progress), times (remaining, finish, print time),
  temperatures with a small chart, print name with the G-code thumbnail, and cool-down after the print. You choose the
  widgets, their size and where they sit: drag them right in the camera window.
- Three modes: **normal**, **mini** (a small preview that stays on top of other windows, with an info strip below the
  image whose content you choose) and **full screen** (F11, on macOS ⌃⌘F).
- Per printer: start mode, size, position, monitor and "always on top". The window can remember where you left it.
- A pin in the window shows whether it stays on top and switches it with one click; the mini preview has a thin
  outline, so it stands out even over dark windows.
- Reconnects automatically when the camera or Wi-Fi drops out.
- Closes by itself when the printer is switched off and opens again at the same place when it is back (can be
  switched off).

### Recording and dashcam

- **Recording** of the camera to MP4 without re-encoding: **Start recording** / **Stop recording** in the printer's
  menu or the record button in the camera window, or **Record prints automatically** on the printer's **Camera**
  sub-tab (off by default), which records every print from its start to a minute after its end, also without an open
  camera window. **Play last recording** and **Open recordings folder** are in the printer's menu.
- The recordings go to the Videos (Windows, Linux) / Movies (macOS) folder under `LayerPeek`, one subfolder per printer, named
  after the time and the print. On the **Recording** tab you can change the folder and the total size limit (50 GB by
  default): above it the oldest recordings are deleted, and recording stops below 5 GB of free space.
- **Dashcam:** **Keep the last minutes (dashcam)** on the printer's **Camera** sub-tab (off by default) keeps the last
  2 minutes of the camera in memory during a print (1–10 min on the **Recording** tab, about 8 MB per minute and
  printer; nothing is written to the disk until it is saved). They are saved, together with 30 s after the event, on a
  print error, when the printer needs attention, when the print is stopped and when print failure detection raises an
  alarm (each can be switched off), or by hand with **Save the last 2 min** in the printer's menu or in the context menu
  of the camera window.
- A failed recording or a failed save of the last minutes shows a notification.
- **Timelapse** and **print failure detection** are experimental, see [Experimental features](#experimental-features).

### Notifications

- Print started, finished, paused, resumed, stopped, error, needs attention, printer offline.
- "N minutes remaining" reminder, so you can be at the printer when the print ends.
- Optional "printer cooled down" notification, so you know when you can switch it off.
- Sound off, on for important events only, or on for all events.

### Diagnostics

- Printer model and firmware, current state and the time of the last update.
- Nozzle and bed temperatures (actual and target), hotend and print fan speeds, print speed, flow and Z height.
- Live temperature chart for the nozzle and the bed: last 30 minutes, 2 hours or 24 hours (kept in memory only).

### Troubleshooting built in

- The **About** window saves a diagnostic bundle (logs, version and system info, settings without passwords) or copies
  a short report to the clipboard, so a bug report takes a minute.

## Experimental features

Some features are marked as **experimental**: in the settings they carry an **Experimental** badge, and the menu items
that start them end with "(experimental)". They work and are covered by tests, but they were tuned on limited data,
so they may change in a later version or not always work reliably. All of them are off until you switch them on or
start them. Tried one? Please tell us how it went in an [issue](https://github.com/pfoltynek/LayerPeek/issues): real
prints, especially failed ones, help the most.

### Print failure detection

LayerPeek can watch a print through the camera and warn you when something goes wrong on the bed. The detector
**Change on the bed** notices a part that vanished or moved and new material on the bed (spaghetti, a part torn off).

<p align="center">
  <img src="docs/images/en/settings-detection.jpg" alt="Settings, Detection sub-tab of the CORE One: watching switched on, the bed region over the camera picture, the Change on the bed detector with its sensitivity and the Dark filament option" width="620">
</p>

- **Turn it on** in two places (off by default): **Look for print failures in the camera image** on the **Recording**
  tab (for all printers), and **Watch the prints of this printer with the camera** on the printer's **Detection**
  sub-tab. The printer needs its camera switched on.
- **Bed region:** the part of the picture that is watched. Drag a new rectangle, move it or change its size at a corner
  with the mouse, or use the arrow keys (Shift+arrows change its size). **Whole frame** watches the whole picture,
  **Load frame** takes a new picture from the camera and, for a Core One, **Default for Core One** restores its preset
  (which a Core One also gets by default).
- **Sensitivity:** 0–100, 50 by default. Higher means more alarms, also false ones; lower means fewer alarms, but a
  failure may be missed.
- **The alarm** is a notification "Possible print failure – Change on the bed" with a snapshot of the camera, with the
  same sound as a print error. Clicking it opens the camera window. Its **False alarm** button keeps a local record for
  tuning: nothing leaves the computer and the sensitivity does not change.
- **Defaults on the Recording tab:** one alarm per print and kind of failure (**Alarm** can switch to again every
  10 min while it lasts), a JPEG snapshot of every alarm in the printer's recordings folder (**Save a snapshot of every
  alarm**) and the camera checked every 2 s (**Check the camera every (s)**, 2–5 s). A running dashcam saves the last
  minutes.
- It runs only while printing and with the chamber light on, decodes only key frames, works without an open camera
  window, and the camera picture stays on your computer.
- **Dark filament** *(experimental, off by default)* on the **Detection** sub-tab: for black or very dark filament, a
  smaller darkening of the bed counts as a change. On a dark sheet it finds a little more, with a higher risk of false
  alarms.
- **Limitations:** it does not notice the quality of the first layer, problems at the nozzle or defects inside the
  part. It is less reliable with dark filament on a black sheet (also with **Dark filament**). With the whole frame as
  the region, the moving parts of the printer can cause false alarms. It was tuned on simulated failures and one real
  successful print of a Core One with a Buddy3D camera, not yet on real failed prints, so it may miss a failure or
  raise a false alarm.

### Printing into the air

- A second detector on the printer's **Detection** sub-tab, **off by default**, offered only for printers whose bed moves
  down while printing (Core One, Core One L, XL, XL+); other models don't show it.
- It notices that the printer goes on printing (the Z axis rises) but nothing grows on the bed any more, e.g. filament
  that ran out unnoticed, a slipping extruder or a clogged nozzle. In a good print the top edges of the parts stay at the
  nozzle; when nothing is printed, they move down with the bed.
- It watches your bed region extended up to the nozzle, so no extra region is needed.
- **Limitations:** it reports the failure only after the Z axis rose another ~3 mm (minutes, half an hour and more on
  slow prints). It does not judge parts mostly hidden under the head or the first ~6 mm after the start. A wipe tower
  that keeps growing can hide the failure, and one of several parts that stops growing is not reported. **A part with a
  wider lower step that ends, or several parts of which most end earlier, can raise a false alarm.** The failures it
  was tuned on are simulated; no real print into the air has been recorded yet.

### Timelapse

A timelapse is a short video of the whole print: one frame every 30 s by default, none while the print is paused,
played at 30 frames per second. It is saved as `…_timelapse.mp4` in the printer's recordings folder and counts in the
size limit of the recordings.

- **By hand:** **Start timelapse (experimental)** / **Stop timelapse (experimental)** in the printer's menu, or the
  stopwatch button in the camera window. While a timelapse is taken, the window shows an amber **TL** (dimmed while
  the print is paused). **Play last timelapse** is in the printer's menu.
- **Automatically:** **Take a timelapse of prints** on the printer's **Camera** sub-tab (off by default) takes one of
  every print, from its start to a minute after its end, also without an open camera window.
- **Time between frames:** next to the **Timelapse** heading on the **Recording** tab, 5–600 s.
- **Every N-th layer (estimate):** switch **Every N seconds** next to the heading to take a frame when a new layer
  starts (N = 1–100, 1 by default), plus one at the start and one of the finished part. PrusaLink reports no layers, so
  LayerPeek estimates them from the height of the Z axis at every poll (z-hops are filtered out). Layers shorter than
  about two polls merge, and rarely a z-hop or a tool change adds a frame. Tested on a real Core One print: every
  layer was found with polling every 2–5 s.
- **Limitation:** the frames are key frames of the camera stored without re-encoding, so a frame can be up to about
  2 s off the interval with a Buddy3D camera.

### Timelapse from a recording

**Create timelapse from recording… (experimental)** in the printer's menu asks for a LayerPeek recording and makes a
timelapse of it with the same time between frames, saved next to it as `…_recording_timelapse.mp4`. A recording split
by a camera dropout (`…-2.mp4`) is taken as a whole. The menu item shows the progress and cancels it; a notification
tells you when it is done.

### Export a timelapse to JPEG

**Export timelapse to JPEG… (experimental)** in the printer's menu asks for a LayerPeek timelapse and saves its frames
as numbered JPEG files (`0001.jpg`, …) in a folder next to it, for example for your own video editing. The progress
and cancelling are in the menu item, a notification tells you when it is done, and the folder counts in the size limit
of the recordings.

## Supported printers

Any Prusa printer with **Buddy firmware 6.x and PrusaLink**:

| Printer | Status |
|---|---|
| Prusa CORE One | ✅ tested (with the Buddy3D camera) |
| Original Prusa MK4 / MK4S | 🟡 should work, not tested yet |
| Original Prusa MK3.9 / MK3.9S, MK3.5 / MK3.5S | 🟡 should work, not tested yet |
| Original Prusa XL | 🟡 should work, not tested yet |
| Original Prusa MINI / MINI+ | 🟡 should work, not tested yet |
| Original Prusa MK3 / MK3S (8-bit firmware) | ❌ the printer has no built-in PrusaLink |

All printers with Buddy firmware 6.x share the same PrusaLink API. Do you run the app with another model? Please
fill in a short [printer compatibility report](https://github.com/pfoltynek/LayerPeek/issues/new?template=printer_compatibility.yml) (a checklist, one run on Windows, macOS or Linux is
enough), so we can mark it as tested.

The camera is optional. Without it you still get the tray icon, notifications and diagnostics. The camera has to
provide an **RTSP H.264** stream reachable from your computer, for example the Prusa Buddy3D camera or most IP
cameras.

| Platform | Status |
|---|---|
| Windows 10 or 11 (x64) | ✅ supported |
| Windows 11 (ARM64) | ✅ supported |
| macOS 14 or later (Apple Silicon) | ✅ supported since 0.3.0 (menu bar app) |
| Linux (x64): KDE Plasma 5.27+ or GNOME with the AppIndicator extension; Ubuntu/Kubuntu 24.04 and 26.04 LTS and the latest Ubuntu, Debian stable, Arch Linux, CachyOS | ✅ supported from the first Linux release (AppImage); Ubuntu 22.04 and Fedora are not supported |

## Quick start

> [!TIP]
> The full **[user manual](manuals/en/manual.md)** walks through every feature on Windows, macOS and Linux. It is also
> available in Čeština, Slovenčina, Deutsch, Español, Français, Italiano and Polski: see [all languages](manuals/README.md).

### 1. Download

Get the latest build from the [Releases](https://github.com/pfoltynek/LayerPeek/releases) page.

#### Windows

| | x64 (Intel and AMD processors) | ARM64 (e.g. Snapdragon laptops) |
|---|---|---|
| **Installer** | `LayerPeek-X.Y.Z-win-x64-Setup.exe` | `LayerPeek-X.Y.Z-win-arm64-Setup.exe` |
| **ZIP** | `LayerPeek-X.Y.Z-win-x64.zip` | `LayerPeek-X.Y.Z-win-arm64.zip` |

- **Installer:** installs for your user only, without administrator rights, into `%LOCALAPPDATA%\LayerPeek` and adds
  LayerPeek to the Start menu. Uninstall it in **Settings → Apps**.
- **ZIP:** unpack it anywhere and run `LayerPeek.exe`.

Which one? Open **Settings → System → About** and look at **System type**: "x64-based processor" means the `win-x64`
files, "ARM-based processor" the `win-arm64` files. Switching an installed x64 version to the ARM64 one is a manual
step: uninstall the x64 version in **Settings → Apps**, then install the ARM64 version. Both use the same folder,
settings and passwords, and an installation never switches the architecture by itself (each one updates within its own
build).

> [!IMPORTANT]
> Updates within 1.x keep your settings; settings files of older versions always load. Builds are not
> code-signed, so Windows SmartScreen shows "Windows protected your PC" with an "Unknown publisher". Click **More info → Run anyway**, or
> [build the app yourself](#building-from-source).

Uninstalling keeps your settings (`%APPDATA%\LayerPeek`) and passwords (Windows Credential Manager), and the installer
leaves its own log in `%LOCALAPPDATA%\velopack`. You can delete them by hand. The app's logs in
`%LOCALAPPDATA%\LayerPeek\logs` are deleted with the app. Installing over the ZIP version replaces that folder too,
including the ZIP version's logs.

#### macOS (Apple Silicon)

- **Disk image** `LayerPeek-X.Y.Z-osx-arm64.dmg`: open it and drag **LayerPeek** to **Applications**.
- **Archive** `LayerPeek-X.Y.Z-osx-arm64.tar.gz`: contains `LayerPeek.app`; unpack it and move the app to Applications.

Since version 0.3.0 LayerPeek is also released for macOS. It lives in the menu bar only, without a Dock icon, and has
the same features as on Windows, including notifications and the camera window.

> [!IMPORTANT]
> The macOS builds are only ad-hoc signed and **not notarized** by Apple, so Gatekeeper blocks the first start
> ("Apple could not verify…"). Click **Done**, then open **System Settings → Privacy & Security**, click **Open Anyway**
> next to the message about LayerPeek, confirm with your password or Touch ID and open the app again. Advanced users can
> remove the quarantine flag of the downloaded app instead: `xattr -dr com.apple.quarantine /Applications/LayerPeek.app`.
> Start the app from Applications, not straight from the disk image: "Open at Login" works only there.

On macOS 15 and later, the first connection to a printer or camera asks for **Local Network** access: click **Allow**.
If you denied it, turn LayerPeek on in **System Settings → Privacy & Security → Local Network**.

This software uses code of [FFmpeg](https://ffmpeg.org/) licensed under the LGPLv3 or later and its source can be
downloaded here: every release on the [Releases](https://github.com/pfoltynek/LayerPeek/releases) page attaches it as
`ffmpeg-source-X.Y.Z-windows.tar.xz` and `ffmpeg-source-X.Y.Z-macos.tar.xz` (see
[Third-party components](#third-party-components)).

#### Linux (x64)

- **AppImage** `LayerPeek-X.Y.Z-linux-x64.AppImage`: one file, no installation and no administrator rights. Save it to
  a folder of your own, for example `~/Applications`, make it executable (`chmod +x`) and start it. The first start
  offers to add LayerPeek to the application menu and to start it after you log in.

LayerPeek runs on Wayland by default (X11 on request) and lives in the system tray: on KDE Plasma out of the box, on
GNOME with the AppIndicator extension (on by default on Ubuntu). Passwords go to the keyring of your desktop (Secret
Service: GNOME Keyring, KWallet or KeePassXC). On Wayland the desktop places the windows, so "always on top" of the mini
preview needs a window rule on KDE; the [user manual](manuals/en/manual.md#23-linux) explains it, together with FUSE,
updates and uninstalling. The Linux release attaches its sources as `ffmpeg-source-X.Y.Z-linux.tar.xz` and
`appimage-runtime-source-X.Y.Z-linux.tar.xz` (the AppImage runtime with libfuse, LGPL-2.1).

### 2. Enable PrusaLink on the printer

On the printer, open **Settings → Network → PrusaLink**. Check that PrusaLink is enabled and note the **user name**
(the default is `maker`), the **password** and the printer's **IP address**.

### 3. Add the printer

1. A Prusa icon appears in the Windows notification area, the macOS menu bar or the Linux system tray. On Windows you may need to pin it
   from the hidden-icons area (`^`).
2. Open the tray menu, choose **Add printer…** and fill in:
   - **Name:** any name you like.
   - **Address:** an IP address or host name, e.g. `192.168.1.20` or `http://prusa-mk4.local`.
   - **User name** and **Password:** the values from step 2.
3. Click **Test connection**, then **Save**.

The icon starts showing the printer's state immediately.

### 4. Turn on the camera (optional)

In the printer's settings, enter the camera's RTSP address, e.g. `rtsp://192.168.1.21/live` for the Buddy3D camera.
Don't put a user name or password in the URL. Click **Test camera**, save, and choose **Show camera** in the printer's
submenu.

### Other settings

- **Notifications:** which events you want, the sound mode and the "minutes remaining" reminder.
- **Camera window:** start mode, size, monitor and always on top, and whether the window closes when the printer turns
  off and opens again when it is back on (on by default).
- **Recording:** the folder and size limit of the recordings, the dashcam and the experimental timelapse and print
  failure detection.
- **Widgets:** which overlay widgets are shown, their settings (e.g. the nozzle and bed cool-down thresholds of each
  printer), card opacity and layout.
- **General:** how often the printers are polled, the language and detailed logging; on Linux also X11 (XWayland)
  instead of Wayland.
- **Camera:** settings for all cameras: the frame rate of the mini preview (Economy 10 fps, Balanced 15 fps by default,
  Smooth with every frame, or a custom limit of 1–30 fps), the frame rate label in the mini preview (on by default) and
  hardware decoding (**Automatic** by default, or **Off**; on Windows and Linux the processor decodes in both modes for now).
- **Startup and updates:** start LayerPeek after you sign in to Windows (on by default: the installer switches it on;
  only the installed version).
  On macOS: **Open at Login** (off by default; only for LayerPeek.app copied out of the disk image, e.g. to Applications).
  If you turned LayerPeek off in System Settings → General → Login Items, only you can allow it there again; the
  settings window offers a button that opens that page. On Linux: **Start after I log in**, the application menu entry
  and **Uninstall…** (only when LayerPeek runs from its AppImage). **Check for updates automatically** (on by default: shortly
  after the start and then once a day LayerPeek asks GitHub for a new version), whether updates offer pre-release
  versions, and **Check now**. A new version shows up as an item in the tray / menu bar menu and once as a
  notification: the installed Windows version and LayerPeek.app on macOS download it, quit and start the new version;
  the ZIP version opens the release page. On macOS the app updates itself only from a permanent place such as
  Applications, not straight from the disk image or Downloads; on Linux the AppImage replaces itself, only in a folder
  you can write to.

### Where data is stored

| What | Where (Windows) | Where (macOS) | Where (Linux) |
|---|---|---|---|
| Settings | `%APPDATA%\LayerPeek\settings.json` | `~/Library/Application Support/LayerPeek/settings.json` | `~/.config/LayerPeek/settings.json` |
| Passwords | Windows Credential Manager | login Keychain | keyring (Secret Service) |
| Logs | `%LOCALAPPDATA%\LayerPeek\logs` | `~/Library/Logs/LayerPeek` | `~/.local/state/LayerPeek/logs` |

The temperature history is kept only in memory and is never written to disk. What the update check remembers (when it
last checked, the newest version it found) is in `update-state.json` next to the settings. The app makes no connections
except to the printers and cameras you add and, unless you switch the update check off, to GitHub (the list of
LayerPeek releases, without any account or token, and the download of an update you start).

## Roadmap

- `winget install` after the 1.0.0 release
- Code-signed builds (no SmartScreen warning) and installation through Homebrew on macOS. This depends on funding the
  signing certificates (Apple Developer Program, Windows code signing); sponsorship options will follow.

Have an idea? [Open an issue](https://github.com/pfoltynek/LayerPeek/issues).

## FAQ

**Does it work outside my home network?**
No. The app talks to the printers directly over the LAN (PrusaLink). You can use a VPN to your home network. Prusa
Connect is not supported: it has no public API for third-party apps.

**Does it replace Prusa Connect or PrusaLink web?**
No, it complements them. It is the quick "glance" view on your desktop. For uploading files and starting prints, open
the PrusaLink web from the tray menu: it signs you in automatically.

**Can it control the printer (pause, stop)?**
Not in this version. It is a monitoring tool on purpose: read-only access is safer for a tool that runs all the time.

**Does it slow the printer down?**
No. It asks for the state every few seconds (configurable), the same way the PrusaLink web does.

## Building from source

### Prerequisites

- [.NET SDK 11](https://dotnet.microsoft.com/download/dotnet/11.0). The exact version is pinned in
  [`global.json`](global.json); only stable SDK releases are used, no previews.
- Git.
- For a **Native AOT publish** only: on Windows the Visual Studio Build Tools with the *Desktop development with
  C++* workload (for Windows ARM64 also the component *MSVC ARM64/ARM64EC build tools*), on macOS the Xcode Command Line
  Tools, on Linux `clang` and `lld` (release builds come from an Ubuntu 24.04 build container, `build/linux/container.sh`).
- The first build downloads the official FFmpeg source (~12 MB, verified by SHA-256) and compiles a minimal LGPL
  build of the camera libraries from it, once: on Windows with [MSYS2](https://www.msys2.org/) and MinGW-w64
  (`winget install MSYS2.MSYS2`, then the packages `make diffutils mingw-w64-x86_64-gcc mingw-w64-x86_64-nasm`; a few
  minutes), on macOS with the Xcode Command Line Tools (about a minute), on Linux with `clang`, `make` and `nasm`. Without the toolchain the build stops at once
  with instructions; `dotnet build -p:LayerPeekFFmpegEnabled=false` builds without the camera libraries.

See [docs/prerequisites.md](docs/prerequisites.md) for details (in Czech).

### Build, test, run

```bash
git clone https://github.com/pfoltynek/LayerPeek.git
cd LayerPeek

dotnet build                                      # build the whole solution
dotnet test                                       # run all tests
dotnet run --project src/LayerPeek.App  # start the tray app
```

No printer at hand? The repository contains a [simulator](docs/simulator.md) of PrusaLink printers and an RTSP camera
for development (in Czech).

### Native AOT publish

```bash
dotnet publish src/LayerPeek.App -c Release -r win-x64     # on Windows
dotnet publish src/LayerPeek.App -c Release -r win-arm64   # on Windows x64, for Windows on ARM64
dotnet publish src/LayerPeek.App -c Release -r osx-arm64   # on macOS
dotnet publish src/LayerPeek.App -c Release -r linux-x64   # on Linux
```

AOT code can't be cross-compiled between operating systems: build Windows binaries on Windows, macOS binaries on
macOS and Linux binaries on Linux. The Windows ARM64 build is cross-compiled on Windows x64 (its camera libraries with
[llvm-mingw](https://github.com/mstorsjo/llvm-mingw), downloaded on the first such build); it cannot be started there.

### Making a release

Releases are built locally with PowerShell 7.2+ scripts in `scripts/` (build, tests, AOT publish, smoke test, archives,
SHA-256 checksums, GitHub release). The version comes from `<Version>` in `Directory.Build.props` and the release notes
from [CHANGELOG.md](CHANGELOG.md). One command, `pwsh scripts/release.ps1 -Version X.Y.Z` (try `-DryRun` first), runs the
Gitflow release (release branch, merge into `main` with the tag `vX.Y.Z`, merge back into `develop`), creates the
draft GitHub release, builds the tag and uploads it into the draft, asking before every push and upload. The same
command runs on the Windows machine and on the Mac, in either order: the second machine skips the Gitflow steps, uploads
its files into the same draft and then offers to publish it (confirmed by typing the version). GitHub releases are
immutable, so a release is published only with the files of both operating systems. Every run ends with the exact next
step and the machine to run it on. See [docs/release.md](docs/release.md) for the full procedure (in Czech).
The checks on a Mac that only a person can do (Gatekeeper, macOS permissions, Open at Login, monitors, a sleeping
display) are collected in one walk-through in [docs/macos-manual-testing.md](docs/macos-manual-testing.md) (in Czech).

### Project structure

| Path | Contents |
|---|---|
| `src/LayerPeek.Core` | domain model, abstractions, monitoring and event detection (no UI, no HTTP specifics) |
| `src/LayerPeek.PrusaLink` | PrusaLink REST client and the local web proxy |
| `src/LayerPeek.Camera.FFmpeg` | RTSP/H.264 camera feed via FFmpeg |
| `src/LayerPeek.Detection` | print failure detectors from the camera image (pure C#) |
| `src/LayerPeek.App` | Avalonia tray app, windows, platform specifics |
| `tests/` | xUnit v3 unit, UI (Avalonia headless) and E2E tests |
| `tools/` | developer tools, e.g. the PrusaLink printer and camera simulator |
| `docs/` | architecture and API notes (in Czech) |
| `tasks/` | task backlog (in Czech) |

Built with [.NET](https://dotnet.microsoft.com/), [Avalonia UI](https://avaloniaui.net/),
[CommunityToolkit.Mvvm](https://github.com/CommunityToolkit/dotnet) and [FFmpeg](https://ffmpeg.org/).

### How this project is made

This project is developed with the help of AI: most of the code, tests and documentation were written with
[Claude Code](https://claude.com/claude-code) under the maintainer's direction. Every product decision is made by the
maintainer, every change goes through automated tests (unit, headless UI and end-to-end tests against a printer
simulator) and a review, and the app is tested on a real printer. The whole process is public: the task backlog is in
`tasks/`, the agent instructions in `.claude/agents/` and the coding rules in [CLAUDE.md](CLAUDE.md).

## Contributing

Contributions are welcome: bug reports, ideas, translations and pull requests. See [CONTRIBUTING.md](CONTRIBUTING.md)
for the details.

- **Bugs and ideas:** open an [issue](https://github.com/pfoltynek/LayerPeek/issues). Include your printer
  model, firmware version and OS. The diagnostic bundle from the About window helps a lot.
- **Translations:** UI strings are in `src/LayerPeek.App/Resources/Strings.*.resx`. Fixes and new languages
  are very welcome.
- **Pull requests:** the project uses Gitflow. Branch from `develop` and open the PR against `develop`.
  `dotnet build` and `dotnet test` must pass with **zero warnings**, because warnings are treated as errors.
- **Native AOT:** no unconstrained reflection, `System.Text.Json` only through source-generated contexts, and any new
  NuGet package must be trim/AOT compatible. See [CLAUDE.md](CLAUDE.md) for the full coding rules.
- **Language:** code, comments and commit messages are in English. Task and design notes in `tasks/` and `docs/` are
  in Czech.

There is no CLA. By submitting a contribution you agree that it is licensed under the project's license
(GPL-3.0-only).

### Security

Please don't report security issues in public issues. Use GitHub's
[private vulnerability reporting](https://github.com/pfoltynek/LayerPeek/security/advisories/new) instead.
See [SECURITY.md](SECURITY.md).

PrusaLink on the printer offers only plain HTTP with an MD5 Digest login. How to protect it (the printer's password,
a separate network, HTTPS through a Caddy or nginx reverse proxy) is described in the user manual:
[Securing access to PrusaLink](manuals/en/manual.md#14-securing-access-to-prusalink).

## License

Copyright © Petr Foltýnek

This program is free software: you can redistribute it and/or modify it under the terms of the
**GNU General Public License, version 3 only** (SPDX: `GPL-3.0-only`). See [LICENSE](LICENSE) for the full text.

This program is distributed in the hope that it will be useful, but **without any warranty**; without even the
implied warranty of merchantability or fitness for a particular purpose.

### Third-party components

The app bundles the native **FFmpeg** libraries, which are licensed under the LGPL. They are dynamically linked and
can be replaced. The FFmpeg license text ships with the app as `FFmpeg-LICENSE.txt`. All third-party components,
their versions and full license texts are listed in the app under **About → Third-party licences…**. Every release
attaches the exact FFmpeg source the libraries were built from, with the build scripts and the configure line
(`ffmpeg-source-<version>-windows.tar.xz`, `ffmpeg-source-<version>-macos.tar.xz`, `ffmpeg-source-<version>-linux.tar.xz`).
The Linux AppImage starts through the AppImage runtime, which contains libfuse (LGPL-2.1); its exact source comes as
`appimage-runtime-source-<version>-linux.tar.xz`.

---

<p align="center">
  If LayerPeek saves you a walk to the printer, please give it a ⭐. It helps other makers find it.
</p>
