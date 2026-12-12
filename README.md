<p align="center"><img src="App/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="88" alt=""></p>
<h1 align="center">HALSwitch</h1>
<p align="center"><strong>Turn off unused virtual audio devices. Bring them back when you need them.</strong></p>
<p align="center">
  <b>English</b> · <a href="README_CN.md">简体中文</a>
  <br>
  macOS 13+ · SwiftUI · Core Audio · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <strong><a href="https://github.com/zayvion/HALSwitch/releases">Download the DMG from GitHub Releases</a></strong>
  <br>
  <sub>For Apple silicon and Intel Macs · No Xcode required</sub>
</p>

Under **Assets** in the latest release, click <code>HALSwitch-&lt;version&gt;-universal.dmg</code>. Open the disk image, drag **HALSwitch** into **Applications**, then launch it from there. If the releases page is empty, the installer hasn’t been published yet. You can build from source below.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/en-dark.png">
    <img src="docs/images/en-light.png" width="610" alt="Studio Loop is enabled, Remote Audio is disabled, and Screen Capture is restricted while in use">
  </picture>
  <br>
  <sub>Native interface with sample devices · <a href="docs/images/en-light.png">Light</a> / <a href="docs/images/en-dark.png">Dark</a></sub>
</p>

Screen recorders, casting tools and remote desktop apps can leave extra inputs and outputs in your Mac’s Sound settings. HALSwitch lets you disable those devices by plug-in. It keeps the original files and a recovery record so you can restore them from the same window.

> [!IMPORTANT]
> HALSwitch is a development build. An idle plug-in was moved and restored on one Mac with matching file integrity checks. Restart behavior and audio in the host app still need testing. Try it on a test Mac first.

## Build from source (optional)

You’ll need macOS 13 or later and the full Xcode app. There are no third-party Swift packages.

```sh
git clone https://github.com/zayvion/HALSwitch.git
cd HALSwitch
open HALSwitch.xcodeproj
```

1. In Xcode, select **HALSwitch → My Mac** and press **⌘R** to build and run.
2. HALSwitch lists devices when the window opens. Press **⌘R** in HALSwitch to scan again. Browsing the list requires no administrator access.
3. To run outside Xcode, find `HALSwitch.app` under **Products**, right-click it and choose **Show in Finder**. Copy the entire app to **Applications** so the embedded helper stays with it.

## Disable and restore devices

> [!WARNING]
> **Changes affect everyone on this Mac.** Save your work and stop playback, recording and casting. If the device is your default input or output, select a different one in **System Settings → Sound** first.

1. **Check what will change.** Click ⓘ for the plug-in filename, version and audio directions. Expand **Affected devices** to see the full list. In the preview, switching off Studio Loop disables both devices it provides.
2. **Disable the plug-in.** Turn off its switch, review the devices in the confirmation window and click **Disable devices**. Approve the macOS administrator prompt. The helper runs only for the requested change.
3. **Verify the result.** Check that the inputs and outputs disappear from **System Settings → Sound**. The disabled entry stays in HALSwitch.
4. **Restore audio.** Turn the switch back on and confirm **Restore devices**. You can also choose **Undo Last Change** or **Restore All**. Review any restricted items that will be skipped. Test recording, playback or casting in the original app.

**When the host app is closed**, an installed plug-in can still be disabled. Without live endpoints, macOS may not reveal a hardware dependency. Verify its name and origin before confirming that it is a standalone virtual device. The switch tracks installation in the HAL directory. Test actual audio in the host app.

**If prompted to repair Info.plist permissions**, review and approve this separately. HALSwitch retains the original, protects an identical copy with `root:wheel 0644` and checks the signature and digest again. Restore keeps these safer permissions by default. If the host app still fails, quit it, open ⓘ → **Restore Original Permissions…** and confirm. This also restores the original write access. HALSwitch refuses to replace changed files or a different vendor installation.

## Troubleshooting

| What you see | What to do |
| --- | --- |
| A device is missing | Open the app that installed it and press **⌘R** in HALSwitch. Only standalone third-party virtual HAL audio plug-ins are supported. Hardware, system components and system extensions are outside its scope. |
| Restricted | Follow the message under the device. Remove it from any aggregate or multi-output device in **Audio MIDI Setup**. For signature or permission issues, contact the vendor and leave permissions intact. |
| Pending | Open the host app and scan again. If the list still hasn’t updated, save your work, restart your Mac and check Sound settings again. |
| Destination occupied | A vendor update may have reinstalled the plug-in. Keep both copies, compare their versions and contact the vendor. Never overwrite either copy. |

## Uninstall and recover

**Run Restore All before deleting HALSwitch.** Check for skipped or pending devices and test each one in its original app. Deleting HALSwitch alone leaves disabled drivers in storage.

When you disable a plug-in, HALSwitch moves the entire `.driver` bundle from `/Library/Audio/Plug-Ins/HAL/` into the `Disabled/` subfolder of the directory below. If you already deleted the app, rebuild and run HALSwitch or press **⇧⌘G** in Finder and enter this path to read `Recovery.txt`. Keep the directory intact until recovery is complete.

```text
/Library/Application Support/HALSwitch/
```

## Updates and tests

Your device list stays on your Mac. By default, HALSwitch checks [GitHub Releases](https://github.com/zayvion/HALSwitch/releases) daily without downloading or installing updates. Open **About HALSwitch** to turn off automatic checks or check manually.

Run `swift test` from the repository root to test the shared logic, or press **⌘U** in Xcode on macOS 14 or later. File operation tests use fixtures in temporary directories.

[Report an issue](https://github.com/zayvion/HALSwitch/issues) · [Contact](mailto:me@lzllzl.cn) · [MIT License](LICENSE) · © 2026 Zayvion
