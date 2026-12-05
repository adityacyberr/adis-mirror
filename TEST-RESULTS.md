# Adi’s Mirror 1.0.0 · build 2

Tested December 4, 2026 on a 16 GB MacBook Air M5, model Mac17,3, running macOS 27.2.1. The build used Swift 6.3.3 and the macOS 26.5 SDK. The executable targets ARM64 and has a macOS 14.0 minimum.

## Results

| Check | Evidence |
| --- | --- |
| Release build | Optimized compilation and bundle assembly succeeded. Both property lists passed validation. |
| Local signing | Strict codesign verification passed on the final bundle. The embedded signature is ad-hoc with the hardened runtime. The sandbox entitlements cover camera, Pictures, user-selected files and bookmarks. There are no network or audio-input entitlements. |
| Release launch | Launch Services opened build 2. A process check confirmed the executable running from the delivered Release folder. One idle sample showed 0.0% CPU and 72,208 KiB resident memory, approximately 71 MiB. Bundle disk usage was 2.8 MiB. The sample is an observation at startup, not a long-running benchmark. |
| Camera on the MacBook | The user reported that the preview and Space-to-save workflow worked on the initial release. This preceded the effects and gesture update. |
| Camera capabilities | AVFoundation reported formats supporting Center Stage, Studio Light, Portrait and Edge Light on the built-in MacBook Air Camera. The new effect observers attached and detached successfully. This probe did not start a session. |
| Native interface | 22 checks passed in a separate AppKit host using the app's actual window controller and views. All five settings sections rendered in light and dark. Images of General, Snaps and the camera-denied popover were visually inspected. |
| Capture, storage and gestures | 50 checks passed. The suite used temporary files, public hand-pose samples and isolated preferences. No personal photos were used or overwritten. |

## Automated coverage

- Quiet startup with a template status item, no preview and no permission request. Opening settings leaves the camera idle.
- Both preview windows, handoff in each direction, closing, minimizing, restoring, persisted geometry, floating level, opacity and Spaces behavior.
- A delayed grant after dismissal cannot start capture. The denial path was tested with an injected permission response. The final lifecycle tests turn off popover animation in the test host to make window timing deterministic.
- Login-status display compared with ServiceManagement. A global shortcut conflict was detected, and a released combination could be registered again.
- Ten filters retain their image extent and become identity at zero intensity. Decoded saved JPEGs matched the corresponding preview render within the test tolerance. A regression test verifies the direction of warm and cool tint.
- Left/right reflection, local filenames, EXIF time and UTC offset, optional watermark, persistent preferences and directory bookmark resolution.
- Thirty simultaneous writes with the same timestamp produced distinct filenames and preserved the existing file.
- Invalid destination, disk-backed recovery, recovery discovery after restart and retry to a different directory. When the recovery directory was also unwritable, the image stayed in memory and a subsequent retry succeeded.
- The victory shutter defaults on, its preference persists, short poses are ignored, a held sign triggers once, a momentary tracking dropout cannot duplicate the photo, and releasing the sign re-arms the shutter.
- Apple Vision recognized a victory photograph and rejected thumbs-up, thumbs-down and pointing. Feeding real sample pixels through the production frame detector produced two shutter callbacks for two held signs separated by release. The four public photographs came from Google's gesture-recognizer example and are outside the release bundle. [Sample provenance](https://github.com/googlesamples/mediapipe/blob/main/examples/gesture_recognizer/python/gesture_recognizer.ipynb)

The test script runs 45 offline checks without external fixtures. For the five additional Vision checks, supply a local directory containing the sample files named `pose-victory.jpg`, `pose-thumbs_up.jpg`, `pose-thumbs_down.jpg` and `pose-pointing_up.jpg` as the first argument to `Scripts/test.sh`.

## Remaining manual verification

- In the updated release, open Quick Mirror, make ✌️, keep holding it, lower it for a second, and repeat. Verify two JPEGs in Finder. Try both hands and your usual lighting. The automated test covered recognition and shutter callbacks separately from the JPEG writer.
- From the sun button, toggle Center Stage and move sideways. Open Video Effects, adjust Studio Light and Edge Light, and inspect a snap for the expected appearance. Actual framing, illumination and optical results require a person in the live preview.
- Verify the camera indicator extinguishes when the final preview closes and resumes correctly after sleep/wake. Test a busy or unplugged camera, multiple displays and Spaces on your setup.
- After installing in Applications, toggle Launch at Login, approve the item if requested, and verify silent launch on the next login. The test suite reads status without changing this Mac's real login registration.
- Verify the remaining physical keyboard and pointer gestures, sustained live frame rate, maximum still resolution and real low-storage behavior. The write-failure tests used controlled invalid or unwritable destinations without filling the Mac's disk.
