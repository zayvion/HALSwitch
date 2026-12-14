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

**Apple can’t verify HALSwitch on first launch?** Click **Done**, then go to **System Settings → Privacy & Security → Security**. Select **Open Anyway** next to HALSwitch only if you trust the source and the download hasn’t been tampered with.

<details>
<summary>See the warning and step-by-step instructions</summary>

<img src="docs/images/macos-verification-zh.png" width="282" alt="macOS verification warning in Chinese with Done at the lower left">

1. Open HALSwitch from Applications. If the warning above appears, choose **Done** to keep the app.
2. Open the Apple menu → **System Settings → Privacy & Security**. Scroll down to **Security**. If HALSwitch isn’t listed, try opening the app again and return to this panel.
3. After verifying the download came from this project, click **Open Anyway** next to HALSwitch. Authenticate if prompted and confirm **Open**. You can then launch the app normally.

These steps apply only to the verification warning shown above. Stop if macOS reports malware or a damaged app. Leave global security settings unchanged. See [Apple’s guide](https://support.apple.com/en-us/102445).

</details>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/en-dark.png">
    <img src="docs/images/en-light.png" width="650" alt="Virtual audio devices showing enabled, disabled, hidden and restricted states, with Restart Audio Service below">
  </picture>
  <br>
  <sub>Native interface with sample devices · <a href="docs/images/en-light.png">Light</a> / <a href="docs/images/en-dark.png">Dark</a></sub>
</p>

## What is a virtual audio device?

Click **What is a virtual audio device?** next to the main window title to see common uses and what happens when you disable a device.

Spot a new input or output in **System Settings → Sound** even though you haven’t plugged anything in? It may be a **virtual audio device** created by software. Think of it as an invisible cable that carries sound from one app to another.

- **Screen recording.** A recorder can capture the sound of a video directly, without using a microphone that would also pick up conversations in the room.
- **Casting.** A casting app can use the device to send audio to your TV. Turning it off may leave you with a picture but no sound.

HALSwitch can temporarily disable these devices and keeps the original files for recovery. **If you’re unsure which app uses a device, leave it as it is.** If a recording or cast goes silent after a change, turn the device back on here and test again in the original app.

> [!IMPORTANT]
> HALSwitch is a development build. An idle plug-in was moved and restored on one Mac with matching file integrity checks. Restart behavior and audio in the host app still need testing. Try it on a test Mac first.

## Build from source (optional)

You’ll need macOS 13 or later and the full Xcode app. On the first build, Xcode fetches [Sparkle](https://sparkle-project.org/) 2.10.1 through Swift Package Manager. Only the separate updater links it.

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

HALSwitch recognizes selected ToDesk and Sunlogin (AweSun) drivers. When it finds a matching installed app, the list shows its icon and localized name above the device name. Unmatched devices keep the waveform icon and original name.

1. **Check what will change.** Click ⓘ for the plug-in filename, version and audio directions. Expand **Affected devices** to see the full list. In the preview, switching off Studio Loop disables both devices it provides.
2. **Disable the plug-in.** Turn off its switch, review the devices in the confirmation window and click **Disable devices**. Approve the macOS administrator prompt. The helper runs only for the requested change.
3. **Restart audio and verify the result.** After disabling, click **Restart Audio Service** and authorize the brief interruption for all users. If you choose **Later**, use the same button in the main window. After the restart, check that the inputs and outputs disappear from **System Settings → Sound**. The disabled entry stays in HALSwitch.
4. **Restore audio.** Turn the switch back on and confirm **Restore devices**. You can also choose **Undo Last Change** or **Restore All**. Review any restricted items that will be skipped. Test recording, playback or casting in the original app.

**When the host app is closed**, an installed plug-in can still be disabled. Without live endpoints, macOS may not reveal a hardware dependency. Verify its name and origin before confirming that it is a standalone virtual device. The switch tracks installation in the HAL directory. Test actual audio in the host app.

**If prompted to repair Info.plist permissions**, review and approve this separately. HALSwitch retains the original, protects an identical copy with `root:wheel 0644` and checks the signature and digest again. Restore keeps these safer permissions by default. If the host app still fails, quit it, open ⓘ → **Restore Original Permissions…** and confirm. This also restores the original write access. HALSwitch refuses to replace changed files or a different vendor installation.

## Troubleshooting

| What you see | What to do |
| --- | --- |
| A device is missing | Open the app that installed it and press **⌘R** in HALSwitch. Only standalone third-party virtual HAL audio plug-ins are supported. Hardware, system components and system extensions are outside its scope. |
| Enabled (hidden) | Like Meeting Bridge above, the driver is loaded but all its devices are hidden from Sound settings. Click ⓘ to see which devices are hidden. |
| Installed | The plug-in is installed with no active devices. Confirm it only provides virtual devices before disabling it. |
| Restricted | Follow the message under the device. Remove it from any aggregate or multi-output device in **Audio MIDI Setup**. For signature or permission issues, contact the vendor and leave permissions intact. |
| Pending after disabling | Save recordings and end calls. Click Restart Audio Service…, confirm and authorize. Audio stops briefly for all users, then devices are rescanned. If still listed, save your work and restart your Mac. |
| Pending after restoring | Open the host app and scan again. If the device is still missing, save your work, restart your Mac and check Sound settings again. |
| Destination occupied | A vendor update may have reinstalled the plug-in. Keep both copies, compare their versions and contact the vendor. Never overwrite either copy. |

## Uninstall and recover

**Run Restore All before deleting HALSwitch.** Check for skipped or pending devices and test each one in its original app. Deleting HALSwitch alone leaves disabled drivers in storage.

When you disable a plug-in, HALSwitch moves the entire `.driver` bundle from `/Library/Audio/Plug-Ins/HAL/` into the `Disabled/` subfolder of the directory below. If you already deleted the app, rebuild and run HALSwitch or press **⇧⌘G** in Finder and enter this path to read `Recovery.txt`. Keep the directory intact until recovery is complete.

```text
/Library/Application Support/HALSwitch/
```

## Updates and tests

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/en-about-dark.png">
    <img src="docs/images/en-about-light.png" width="47%" alt="About HALSwitch with What’s New beside the version and Check for Updates below">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/en-notes-dark.png">
    <img src="docs/images/en-notes-light.png" width="47%" alt="What’s New in 0.1.3, with app recognition and audio restart prompts.">
  </picture>
</p>

On first install and after an upgrade, HALSwitch shows the installed version’s bundled highlights once, when available. Click **Got It** to dismiss them. Reopen them offline from **About HALSwitch → What’s New** or choose **View all releases** to visit GitHub Releases.

By default HALSwitch checks for stable releases at every launch and once a day while it stays open. It reads version metadata from GitHub Pages and falls back to the [GitHub Releases](https://github.com/zayvion/HALSwitch/releases/latest) redirect. Device lists and change history stay on your Mac. Open **About HALSwitch** to opt out or check manually.

- Choose **Download and Install** to verify the selected version and the Ed25519 signatures on the feed and DMG, install the update and reopen HALSwitch. Keep your current version if verification fails.
- **Later** dismisses that version for this session. The window footer and About still offer the update.
- Users of 0.1.1 and earlier need to install a build with the updater manually once. Run HALSwitch from Applications. Update signing is separate from Apple Developer ID signing and notarization.

### Publishing an installable update

Increment both the marketing version and the build number. Run `Scripts/Package.sh --sign-update` on the Mac holding the HALSwitch signing key. Upload the original DMG, `.sha256` and `appcast.xml` from `dist/v<version>/` together to the stable `v<version>` release before marking it Latest. Do not modify the signed feed or repackage the image. For local builds, `Scripts/Package.sh` requires no maintainer key.

Keep a secure backup of the dedicated login keychain entry under account `cn.lzllzl.HALSwitch`. Never commit or publish the private key. Losing it requires users to install a build with a new public key manually.

Run `swift test` from the repository root to test the shared logic, or press **⌘U** in Xcode on macOS 14 or later. File operation tests use fixtures in temporary directories.

[Report an issue](https://github.com/zayvion/HALSwitch/issues) · [Contact](mailto:me@lzllzl.cn) · [MIT License](LICENSE) · © 2026 Zayvion
