<img src="Assets/AppIcon.iconset/icon_128x128@2x.png" alt="Adi’s Mirror camera lens icon" width="88" height="88">

# Adi’s Mirror

**Your reflection, one click away.**

Click the small camera icon in your Mac’s menu bar to see how you look before a call. Your reflection appears just below the icon. Click away and the camera turns off. To take a hands-free selfie, hold up ✌️ while the mirror is open. Your photos stay on your Mac.

Made by **Aditya Cyber**. [Website](https://adityacyber.in/) · [LinkedIn](https://www.linkedin.com/in/adityacyber/)

[Download for Apple Silicon](https://github.com/adityacyberr/adis-mirror/releases/latest) · [Build from source](#build-and-test) · [MIT license](LICENSE)

## Three ways to use it

| When you want to… | Try this |
| --- | --- |
| Check how you look just before a meeting | Click the camera icon in the menu bar or press **⌥⇧M** for a mirrored preview. Click outside it when you're ready. |
| Take a photo with both hands away from the keyboard | Step into frame and hold up **✌️**. Lower your hand, change your pose, and repeat. Each gesture saves a separate JPEG. |
| Find the right camera angle or lighting | Detach **Smart Window**, keep it above your other windows, and use the **sun** button to try the video effects available on your Mac. |

## Install and open

1. On an Apple Silicon Mac running **macOS 14 or later**, download and unzip **Adi-Mirror-1.0.0-macOS-arm64.zip** from [GitHub Releases](https://github.com/adityacyberr/adis-mirror/releases/latest).
2. Drag **Adi Mirror.app** into **Applications** and open it. A camera icon appears in the menu bar. If an earlier copy is running, right-click its icon and choose **Quit Adi Mirror** first.
3. Click the icon or press **⌥⇧M**, then allow camera access when macOS asks. If the permission dialog dismisses the popover, click the icon again.
4. Hold up **✌️**, press **Space**, or click the shutter. Click the folder button to see the JPEG in Finder.

The downloadable app uses local ad-hoc signing and has no Apple notarization. Gatekeeper may block a downloaded copy. You can build the same version locally with the included script. [Build instructions](#build-and-test)

## Using the mirror

The rounded preview keeps the image in proportion and reflects it horizontally. Move the pointer over the image to reveal the controls. From left to right they select a filter, open the snaps folder, take a photo, switch windows and open settings. Click the status icon again, click outside the popover, or press Escape to dismiss it.

In **Smart Window**, drag from the top edge, drag a border to resize, or use the close button in the upper-left corner. The window button returns to Quick Mirror. Control-click the image for window actions, including Minimize. Settings control opacity, floating level, visibility across Spaces and restoration of size and position.

| Shortcut | Action |
| --- | --- |
| ⌥⇧M | Toggle Quick Mirror from any app |
| Space | Take one photo in the focused preview |
| Escape | Close the focused preview |
| ⌘, | Open settings while Adi’s Mirror is focused |
| ⌘⇧M | Open Smart Window while Adi’s Mirror is focused |

**Settings → General** offers alternate global shortcuts and an Off setting. macOS handles registration. If a combination is unavailable, the app shows the error. The status icon also works independently of the shortcut. Right-click it to reach settings, the snaps folder, Smart Window or Quit.

**Make it fit your desktop.** General settings let you select the Mirror, Camera, or Lens menu-bar icon, pick a Compact, Standard, or Large preview, and use light, dark, or system appearance. Smart Window can hide its controls automatically. Move the pointer over the preview to bring them back.

<details>
<summary>See Smart Window settings in dark mode</summary>

<img src="docs/smart-window-settings.png" alt="Smart Window settings for window opacity, always on top, visibility across Spaces, automatic control hiding, position and size" width="660">

</details>

## Victory-sign shutter

The hands-free shutter is enabled by default in both previews. Hold up your index and middle fingers in a V with the other fingers folded. A held sign saves one photo using your current filter, mirroring, watermark and destination. Lower your hand for about a second and repeat for another. Keep your whole hand in frame. Visibility, motion blur and lighting affect recognition.

Apple Vision checks for hand landmarks on this Mac, up to eight times per second while the mirror is visible. Adi’s Mirror discards those landmarks after evaluating the pose. **Settings → Snaps → Victory-sign shutter** controls the feature.

## Center Stage and lighting

Move the pointer over a live preview and click the **sun** in the upper-right corner. Turn on **Center Stage** to keep yourself framed using the camera's native tracking. The in-app control cooperates with the setting in the macOS Video menu.

Click **Video Effects…** to adjust **Studio Light**, **Edge Light** and **Portrait** when offered for the current camera and macOS version. Opening these system controls from Quick Mirror moves the feed into Smart Window so it stays visible while you adjust an effect. The panel lists effects supported by the active camera format and indicates active effects. The system owns the lighting controls. Edge Light uses the screen as a fill light on supported Apple Silicon Macs running macOS 26.2 or later. [Apple’s Edge Light guide](https://support.apple.com/en-us/125934)

When Center Stage, Studio Light, Portrait or background replacement is active, a snap uses the full-resolution processed video frame to preserve the visible effect. Its resolution can differ from a dedicated still capture.

## Photos and filters

Photos default to `~/Pictures/Adi Mirror/Snaps/`. The first snap in a second uses `yyyy-MM-dd_HH-mm-ss.jpg` in local time. Further photos use suffixes such as `_002`. An exclusive filesystem rename publishes each finished JPEG and protects existing photos, including when captures arrive concurrently.

JPEG quality defaults to 95%. Settings control quality, saved-image mirroring, the timestamp watermark, shutter sound and save confirmation. Change Folder opens the native folder chooser and saves a security-scoped bookmark. Choose **Use Default** to return to Pictures.

Original, Black and White, Warm, Cool, Vintage, Cinematic, Soft, High Contrast, Sepia and Noir share a Core Image pipeline for preview and saving. The filter strip renders thumbnails from the current camera image. The intensity slider blends the effect with Original. Choose a default filter, remember the last look across launches, or reset filter preferences in Settings. The preview stays mirrored even when saved-image mirroring is switched off.

The camera uses AVFoundation's photo preset where available, with the largest still dimensions reported for the active format. Actual output dimensions depend on the camera. For devices that expose only video or lack JPEG still capture, the shutter uses the unscaled current frame. File metadata records the shutter time and local UTC offset.

A subtle flash marks each shutter press or gesture. Turn on the shutter sound for an audible cue when posing away from the screen, or use the temporary save confirmation to see the filename.

## If a save fails

Adi’s Mirror displays the write error and holds the image for retry. Open **Settings → Snaps**, choose a writable destination or free space, then use **Retry Save**. Recovery JPEGs live in the app container's Application Support directory and are rediscovered after restart. If storage also prevents creating the recovery copy, the image remains in memory and ordinary Quit waits for you to save it. Keep the app running in that case. If filtering or encoding fails after the camera supplies a JPEG, the error identifies recovery of the original capture.

## Login and privacy

Enable **Launch at login** from the installed Applications copy. The control reads the current `SMAppService.mainApp` status. When approval is required, the settings window provides a link to Login Items. macOS controls registration and approval.

A single video-only capture session serves both previews. The app releases the device when the last preview closes or becomes hidden, and suspends it for sleep or an inactive login session. Settings alone do not request the camera. A denied preview links to **System Settings → Privacy & Security → Camera**. An unavailable camera offers Retry.

All processing runs locally. The signed app requests camera, Pictures, and user-selected file access. It has no microphone or network entitlement, account system or telemetry. Reset All Preferences leaves saved photographs in place.

## Build and test

From this project directory on an Apple Silicon Mac with Xcode or Apple's Command Line Tools and the macOS 26.2 SDK or later installed, run

```sh
./Scripts/build-release.sh
```

The script compiles optimized Swift, assembles **Release/Adi Mirror.app**, signs it, and verifies its signature. Quit a running copy before replacing its bundle. The script uses Apple's frameworks and bundled tools without downloading dependencies. Checked-in icon assets are ready to use. To regenerate every icon size and the menu-bar PDF from the original Core Graphics artwork, run

```sh
REBUILD_ICONS=1 ./Scripts/build-release.sh
```

Run the automated checks in a logged-in macOS graphical session with graphics access. The interface suite opens test windows, uses isolated preferences and substitutes a permission response. It does not use a camera or take a real photograph. An optional directory argument retains images of the rendered settings and denial views.

```sh
./Scripts/test.sh
./Scripts/test-interface.sh
```

| Project item | Contents |
| --- | --- |
| Release | Local build output containing the standalone app |
| Sources | App lifecycle, camera, image processing, recovery, shortcuts and SwiftUI views |
| Assets | App icon set, compiled icon and original menu-bar template |
| Scripts | Release build, icon generator and test runners |
| Tests | Image, filesystem, preference and native interface checks |
| Info.plist and Mirror.entitlements | Bundle identity, usage description, minimum OS and sandbox capabilities |

The release was tested on a 16 GB MacBook Air M5. The image, storage, gesture, and native interface suites passed 72 checks. The test report describes the fixtures and identifies the checks that need a live camera. [Test results](TEST-RESULTS.md)

## Open source

Adi’s Mirror is written in Swift using SwiftUI, AppKit, AVFoundation, Core Image, Vision and ServiceManagement. The MIT license lets you use, adapt and redistribute it with the included copyright and license notice. Bug reports and pull requests are welcome. If reporting a camera issue, include your macOS version, camera model and steps to reproduce. [License](LICENSE) · [Report an issue](https://github.com/adityacyberr/adis-mirror/issues)

Created and maintained by **Aditya Cyber**. [adityacyber.in](https://adityacyber.in/) · [Connect on LinkedIn](https://www.linkedin.com/in/adityacyber/)
