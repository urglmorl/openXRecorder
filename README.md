# openXRecorder

<img src="openXopenXRecorder/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" align="right">

A minimalist macOS menu bar app for recording a display or a single window, with system audio and microphone captured as **two separate tracks** so each one can be edited independently in post.

No Dock icon, no window — the app lives entirely in the menu bar.

## Features

- Record any display, or any specific window on any Space.
- System audio and microphone are written as **two independent AAC tracks** (no mixing), so either can be muted or edited separately.
- A left-click on the menu bar icon during recording stops immediately — no menu digging.
- Configurable output folder (default: `~/Movies/openXRecorder`).
- Output: HEVC video + AAC audio in a QuickTime `.mov` container.

## Requirements

- macOS 13 (Ventura) or later
- Xcode 15 or later to build (tested with Xcode 26)

## Build and run

```bash
git clone git@github.com:urglmorl/openXRecorder.git
cd openXRecorder
open openXRecorder.xcodeproj
```

Then ⌘R in Xcode.

On first use macOS will ask for two permissions:

1. **Screen Recording** — via System Settings → Privacy & Security → Screen Recording. **Restart the app after granting.** macOS's TCC database does not refresh the grant for an already-running process.
2. **Microphone** — prompted when you start your first recording.

## Usage

1. Click the record-circle icon in the menu bar.
2. Pick a source from **Displays** or **Windows ▸ App ▸ Window**.
3. The icon turns solid red. Recording is active.
4. **Click** the icon again to stop. **Right-click** (or Ctrl-click) opens the menu with Cancel, Open Folder, Settings, Quit.
5. Finder opens on the saved `.mov`.

To change the output folder: menu → **Settings ▸ Change Output Folder…**

### Two audio tracks

The output `.mov` contains one video track and two independent audio tracks:

| Track | Source |
|:---:|---|
| 1 | System audio (what was playing on the display) |
| 2 | Microphone (voice-over) |

Final Cut, iMovie, DaVinci Resolve, `ffplay`, and `mpv` all see both tracks. **QuickTime Player plays only track 1** by default — that is a QuickTime Player limitation, not a recording issue. Verify with `ffprobe`:

```bash
ffprobe -hide_banner ~/Movies/openXRecorder/Recording-*.mov
# → 1 video (hevc) + 2 audio (aac, 48 kHz, stereo)
```

## Known limitations

- **You must restart the app after first granting Screen Recording.** TCC does not refresh a running process's grant.
- **Window capture records only the target window's pixels.** Windows stacked on top are not included.
- **If the target window is closed during recording**, the stream ends. The partial recording is still finalized and saved, with an alert explaining what happened.
- **DRM-protected content is silenced** (Apple TV, Apple Music) — system-level behavior of ScreenCaptureKit.
- **The app sandbox is intentionally disabled** for personal-use simplicity. To re-enable it, flip `ENABLE_APP_SANDBOX` in the target's build settings and add an entitlements file with `com.apple.security.device.audio-input` plus a file-access entitlement.

## Architecture

| File | Role |
|---|---|
| [`OpenXRecorderApp.swift`](openXRecorder/OpenXRecorderApp.swift) | SwiftUI `@main` bootstrapping `AppDelegate` |
| [`StatusBarController.swift`](openXRecorder/StatusBarController.swift) | Owns `NSStatusItem`, routes menu actions to the engine |
| [`MenuBuilder.swift`](openXRecorder/MenuBuilder.swift) | Pure function producing `NSMenu` from `(state, content)` |
| [`CaptureTarget.swift`](openXRecorder/CaptureTarget.swift) | `enum { display, window }` with `SCContentFilter` and pixel-size helpers |
| [`SharedContent.swift`](openXRecorder/SharedContent.swift) | Wraps `SCShareableContent.current` with filtering |
| [`PermissionsManager.swift`](openXRecorder/PermissionsManager.swift) | TCC preflight and request; deep-links into System Settings |
| [`RecordingEngine.swift`](openXRecorder/RecordingEngine.swift) | `SCStream` + `AVCaptureSession` + `AVAssetWriter` orchestrator |
| [`MicrophoneCapture.swift`](openXRecorder/MicrophoneCapture.swift) | `AVCaptureSession` microphone capture |
| [`SettingsStore.swift`](openXRecorder/SettingsStore.swift) | `UserDefaults`-backed output-folder persistence |

Notes for contributors:

- Video is written via `AVAssetWriterInputPixelBufferAdaptor` fed from each SC frame's `CVImageBuffer`. This is the canonical path for screen capture and avoids subtle format mismatches that direct `CMSampleBuffer.append` can produce.
- Capture dimensions are rounded to even integers. H.264 / HEVC 4:2:0 chroma subsampling requires even width and height, and HiDPI-scaled display modes can report odd native sizes (e.g. 1800×1169) that otherwise surface as `AVFoundationErrorDomain −11800 / −16122` at finalize time.
- SC and AV delegate callbacks are `nonisolated` and dispatch onto a single serial `DispatchQueue` ("writerQueue"). All `AVAssetWriter` inputs are touched only from that queue.

## License

Licensed under the GNU Affero General Public License v3.0 — see [`LICENSE`](LICENSE) for the full text.

AGPL-3.0 is a strong copyleft license: if you modify this code and run your modified version as a network service, you must make your modified source available to the users of that service. For local use, build, and redistribution of source or binaries, the usual GPL terms apply.

Issues and pull requests welcome.
