# AirQuick

English | [日本語](README.ja.md)

AirQuick is a tweak for rootless jailbroken iOS that lets the stock AirDrop sheet send files to and receive files from Android devices over Quick Share, alongside normal AirDrop with Apple devices. It is injected into `sharingd` and `AirDrop` and adds no new buttons or screens to the share sheet.

**Experimental.** Transfers, save locations, stock UI behavior and device stability still have unresolved issues. Back up your data and make sure you know how to remove the package before installing.

## Features

- Android devices appear as candidates in the stock AirDrop screen.
- Receive from Android with the stock AirDrop consent prompt. Quick Share reception works only while AirDrop receiving is set to Everyone.
- Transfer progress is shown in the stock AirDrop progress UI.
- Transfers upgrade from BLE to a faster path: the shared LAN when available, otherwise the Wi-Fi network the Android device creates for the transfer, so no common LAN is needed (0.1.2 and later; 5 GHz channels preferred since 0.1.5).
- Optional device name used for Quick Share only.
- Optional removal of the 10-minute limit on the "Everyone" receiving setting.

## Requirements

- A rootless jailbreak; the package architecture is `iphoneos-arm64`.
- iOS 15.0 or later, on arm64 or arm64e.
- Package dependencies: `mobilesubstrate` (a Substrate-compatible hooking library), `preferenceloader`, `ldid`.

Verified on real devices: iPhone 12 mini (iOS 17.0) and iPhone 6s (iOS 15.8.8). Sending and receiving on iOS 16, 18, 26 and 27 devices has not been verified.

## Install

Download `com.yyyywaiwai.airquick_<version>_iphoneos-arm64.deb` from the [Releases](https://github.com/yyyywaiwai/AirQuickTweak/releases) page and install it with Sileo, Zebra, Filza or `dpkg -i`.

Installing or updating terminates `sharingd` and `AirDrop` so the new version loads; no respring or reboot is needed. An in-progress share is interrupted, so install when nothing is transferring.

On iOS 15 only, the installer adds a Bluetooth permission record for the AirDrop extension if none exists. An existing permission setting is not overwritten, and a record added by this package is removed on uninstall or downgrade if it is unchanged.

The older `dev.airquick` package is replaced automatically on install (`Conflicts` / `Replaces`).

Changes between releases are listed in [CHANGELOG.md](CHANGELOG.md) ([日本語](CHANGELOG.ja.md)).

## Usage

- **With Apple devices:** use AirDrop as usual.
- **iPhone → Android:** open the Quick Share receive screen on the Android device, then pick it in the stock AirDrop screen from the iOS share sheet. Compare the 4-digit PIN and the shared content, then accept on the Android device.
- **Android → iPhone:** set AirDrop receiving to "Everyone for 10 Minutes", choose the iPhone in Android Quick Share, compare the PIN and content, and accept in the stock AirDrop prompt.

## Settings

In Settings → AirQuick:

- **Quick Share device name** — the name used for Quick Share only; AirDrop and the system device name are unchanged. Up to 100 UTF-8 bytes without control characters; a blank or invalid name uses the system device name. Changes apply when no transfer is in progress.
- **Disable 10min restrictions** (default off) — while on, choosing Everyone is not reverted after 10 minutes. The switch does not switch to Everyone by itself, and manual changes to Receiving Off / Contacts Only still apply. When turned off, the stock limit resumes from the original Everyone selection time. **While this is on, nearby devices can keep discovering the iPhone until you change the receiving setting.**

## Limitations

- Quick Share reception works only while AirDrop receiving is set to Everyone; receiving over "Contacts Only" is not supported.
- Quick Share text and URL shares are limited to 4 MiB of UTF-8.
- Files to send are limited to 4 GiB in total, 64 MiB of free space is kept on the device, and loading an item from the sharing app times out after 30 seconds.
- Received files go to the directory that stock AirDrop provides; reception is refused if no valid destination is available.
- Video, contacts, Live Photos, folders, mixed share types and other apps' file providers are unverified.

## Reporting problems

Install the separate **AirQuick Diagnostics** package (`com.yyyywaiwai.airquick.diagnostics`, a rootless deb on the same [Releases](https://github.com/yyyywaiwai/AirQuickTweak/releases) page), then:

1. Open the **AirQuick診断** (AirQuick Diagnostics) app on the Home Screen and start recording.
2. Reproduce the problem in the stock AirDrop screen.
3. Return to the app, stop, and share the single JSONL file — attach it to a [GitHub issue](https://github.com/yyyywaiwai/AirQuickTweak/issues) together with what you tried (direction, time, whether the file was actually saved on the other device).

No PC is needed. Recording is limited to 10 minutes / 8 MiB per session and does not store raw system logs, device names, UUIDs, MAC addresses, PINs, file names or file contents. See [diagnostics/README.md](diagnostics/README.md) (Japanese) for details.

## Uninstall

Remove `com.yyyywaiwai.airquick` in your package manager (or run `./scripts/uninstall.sh` over SSH) while nothing is transferring. Received files are not deleted.

## Building from source

Requires macOS, Xcode with the iPhoneOS SDK, XcodeGen, Theos (default `$HOME/theos`, override with `THEOS`), `ldid`, `dpkg-deb`, and network access for SwiftPM and the pinned Google Nearby source.

```sh
git clone --recursive https://github.com/yyyywaiwai/AirQuickTweak.git
cd AirQuickTweak
./scripts/build-package.sh
```

The script prepares and verifies the pinned Nearby source, builds the core framework and the tweak, and checks the `.deb`. It uses `gmake` when available; override with `AQ_MAKE`. The package path is recorded in `.theos/last_package`.

Install over USB SSH (`iproxy` in another terminal):

```sh
iproxy --source 127.0.0.1 --udid <UDID> 2222:22
./scripts/install.sh "$(cat .theos/last_package)"
```

`SSH_HOST` / `SSH_PORT` / `SSH_USER` override the connection (defaults `127.0.0.1` / `2222` / `root`).

Other entry points:

- `./scripts/build-diagnostics.sh` — build the diagnostics package.
- `./scripts/test.sh` — host tests.
- `./AirQuickCore/scripts/test.sh` — transport core tests.

## Related repositories

- [AirQuickCore](https://github.com/yyyywaiwai/AirQuickCore) — the shared Quick Share transport core (used here as the `AirQuickCore` submodule).
- [AirQuickApp](https://github.com/yyyywaiwai/AirQuickApp) — the same transport as a standalone app for non-jailbroken iOS.
- [AirQuick-research](https://github.com/yyyywaiwai/AirQuick-research) — research notes and device validation reports.

## Third-party notices

See [THIRD_PARTY_NOTICES.md](https://github.com/yyyywaiwai/AirQuickCore/blob/main/THIRD_PARTY_NOTICES.md); the binary package also ships the license texts under `/var/jb/usr/share/doc/com.yyyywaiwai.airquick/`. Quick Share and AirDrop are trademarks of their respective owners; this project is not affiliated with Google or Apple.
