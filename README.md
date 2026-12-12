# AirQuick

English | [日本語](README.ja.md)

AirQuick is a tweak for rootless jailbroken iOS that lets the stock AirDrop sheet send files to and receive files from Android devices over Quick Share, alongside normal AirDrop with Apple devices. It is injected into `sharingd` and `AirDrop` and adds no new buttons or screens to the share sheet.

Transfers, save locations, stock UI behavior and device stability still have unresolved issues. Back up your data and make sure you know how to remove the package before installing.

<img src="havoc/en-US/01-send.png" alt="Send from the AirDrop sheet to Android" width="46%"> <img src="havoc/en-US/02-receive.png" alt="Accept a transfer from Android in the AirDrop prompt" width="46%">

## Features

- Android devices appear as candidates in the stock AirDrop screen.
- Receive from Android with the stock AirDrop consent prompt. Quick Share reception works only while AirDrop receiving is set to Everyone.
- Transfer progress is shown in the stock AirDrop progress UI.
- File data moves over Wi-Fi: over the shared LAN when the Android device can be reached there; otherwise the connection starts over BLE and switches to the Wi-Fi network the Android device creates for the transfer, so no common LAN is needed (0.1.2 and later; 5 GHz channels preferred since 0.1.5).
- Optional device name used for Quick Share only.
- Optional removal of the 10-minute limit on the "Everyone" receiving setting.

## How it works

AirQuick adds no app and no screen of its own. It makes nearby Android devices with Quick Share show up in the stock AirDrop UI as if they were AirDrop devices, and when you pick one of them it speaks the Quick Share protocol to that device behind the same UI. In the other direction, while AirDrop receiving is set to Everyone, it makes the iPhone visible to Quick Share and shows each incoming Quick Share request in the stock AirDrop consent prompt. Transfers with Apple devices stay with AirDrop itself.

The description below follows the source code. Only the configurations listed under [Requirements](#requirements) have been verified on real devices.

### Where each piece runs

```mermaid
flowchart TB
    subgraph SETTINGS["Settings app"]
        PREFS["AirQuickPrefs.bundle<br/>(opened through PreferenceLoader)"]
    end
    FILTER["AirQuick.plist<br/>(MobileSubstrate filter)"]
    BLEPERM["AirQuickBLEPermission<br/>(run by the install script,<br/>iOS 15 only)"]
    subgraph SHARINGD["sharingd (iOS system daemon behind AirDrop)"]
        T1["AirQuick.dylib"]
        C1["AirQuickCore.framework"]
        T1 -- "uses" --> C1
    end
    subgraph AIRDROP["AirDrop (extension that shows the dedicated AirDrop screen)"]
        T2["AirQuick.dylib"]
        C2["AirQuickCore.framework"]
        MP["AirQuickModernProgress18.dylib<br/>AirQuickModernProgress27.dylib<br/>(loaded only when needed)"]
        T2 -- "uses" --> C2
        T2 -- "uses" --> MP
    end
    ANDROID["Android device<br/>(Quick Share)"]
    HELPER["AirQuickWiFiHelper<br/>(LaunchDaemon running as root)"]
    WIFI["Wi-Fi of the iPhone"]

    PREFS -- "saved settings and<br/>change notification" --> SHARINGD
    FILTER -. "loads AirQuick.dylib into" .-> SHARINGD
    FILTER -. "loads AirQuick.dylib into" .-> AIRDROP
    BLEPERM -. "adds a Bluetooth permission<br/>record if none exists" .-> AIRDROP
    SHARINGD -- "local UNIX socket" --> HELPER
    AIRDROP -- "local UNIX socket" --> HELPER
    HELPER -- "joins the transfer Wi-Fi,<br/>then restores the previous network" --> WIFI
    SHARINGD <-- "Quick Share<br/>(BLE / Wi-Fi)" ----> ANDROID
    AIRDROP <-- "Quick Share<br/>(BLE / Wi-Fi)" ----> ANDROID
```

The package installs these pieces:

- `AirQuick.dylib` is the tweak. `AirQuick.plist` is its MobileSubstrate filter, the file that tells the hooking library which processes to load a tweak into, and it lists only `sharingd` and `AirDrop`.
- `sharingd` is the iOS system daemon behind AirDrop. Here the tweak adds Android devices to the AirDrop candidates shown in the share sheet and starts the send when one of them is chosen. It also does all receiving: it reads the AirDrop receiving setting about every 2 seconds, makes the iPhone visible to Quick Share while the setting is Everyone, and hands each incoming request to the stock consent prompt. The option that removes the 10-minute limit is applied here too (`Sources/AirQuickTweak/Tweak.x`, `AQLifecycle.x`, `AQReceiving.x`, `AQEveryoneTimeout.xm`).
- `AirDrop` is the system extension that shows the dedicated AirDrop screen. Here the tweak adds Android devices to that screen's list, starts the send, and passes progress to the screen. The screen is built differently depending on the iOS version, so the tweak handles the older screen (`AQBrowser.x`) and the newer screen (`AQModern*.x*`) separately.
- `AirQuickCore.framework` is the Quick Share transport: it finds devices, connects, and moves the data. The tweak uses it in both processes. It is built from [AirQuickCore](https://github.com/yyyywaiwai/AirQuickCore).
- `AirQuickModernProgress18.dylib` and `AirQuickModernProgress27.dylib` draw the progress display on the AirDrop screens of iOS 18 and iOS 27. Inside `AirDrop` the tweak loads the matching one only when that screen is present. They work only on the two system builds that were analyzed (iOS 18.0 22A3354 and iOS 27.0 24A437), and neither has been tested on a device. On a screen with no usable progress path, the status is shown as text in the candidate name.
- `AirQuickWiFiHelper` is a LaunchDaemon, a background program that the system starts and keeps running, and it runs as root. It is the only piece that changes the Wi-Fi connection. The tweak reaches it through a local UNIX socket, a connection that never leaves the device (see [Safeguards of the Wi-Fi helper](#safeguards-of-the-wi-fi-helper)).
- `AirQuickPrefs.bundle` is the settings page. The Settings app opens it through PreferenceLoader, and the tweak reads the values it saves.
- `AirQuickBLEPermission` is run by the install script, on iOS 15 only. There the tweak's Bluetooth scan counts as a request from the `AirDrop` extension, and it does not start unless that extension has a Bluetooth permission record. This step adds the record only if none exists (see [Install](#install)).

### Sending to Android

```mermaid
sequenceDiagram
    actor U as You
    participant UI as Stock AirDrop UI
    participant AQ as AirQuick.dylib
    participant CORE as AirQuickCore
    participant DROID as Android device

    U->>UI: Open the share sheet or the AirDrop screen
    UI->>AQ: The list of nearby devices starts (hooked)
    AQ->>CORE: Start looking for Quick Share devices
    CORE-->>DROID: Search over BLE and the LAN
    DROID-->>CORE: Found
    CORE->>AQ: Device list changed
    AQ->>UI: Add a candidate for the Android device
    UI-->>U: The Android device appears next to Apple devices
    U->>UI: Tap the Android candidate
    UI->>AQ: Send request (only candidates added by AirQuick are taken over)
    AQ->>CORE: Send the shared items to this device
    CORE->>DROID: Connect and run the UKEY2 key exchange
    Note over CORE,DROID: Both devices derive the same 4-digit confirmation code
    CORE->>AQ: Waiting for acceptance, with the code
    AQ->>UI: Show the code on the Android candidate
    U->>DROID: Compare the code and the content, then accept on the Android device
    DROID->>CORE: Accepted
    CORE->>DROID: File data (network path as in the diagram below)
    loop While data is being sent
        CORE->>AQ: Progress
        AQ->>UI: Progress update in the form the stock UI uses
    end
    CORE->>AQ: Finished
    AQ->>UI: Mark the candidate as sent
    UI-->>U: The stock progress display shows the transfer as sent
```

- The tweak looks for Quick Share devices only while a stock AirDrop list is open.
- A tap is passed to Quick Share only when the tapped candidate is one that AirQuick added. A tap on an Apple device goes to the stock AirDrop code as before.
- The 4-digit confirmation code comes from UKEY2, the key exchange that Quick Share runs when two devices connect. Both devices derive the same code, and you compare the two before accepting. On the iPhone the code appears with the Android device's name in the AirDrop list, on some screens labelled `PIN`.
- AirQuickCore reports the transfer as waiting for acceptance, sending (with the fraction sent so far) and finished. The tweak turns these reports into the progress updates the stock UI already uses, so the progress display you see is the stock one. On a screen where that is not possible, the status is shown as text in the candidate name.

### Receiving from Android

```mermaid
sequenceDiagram
    actor U as You
    participant IOS as Stock AirDrop
    participant AQ as AirQuick.dylib in sharingd
    participant CORE as AirQuickCore
    participant DROID as Android device

    U->>IOS: Set AirDrop receiving to Everyone
    AQ->>IOS: Read the receiving setting (about every 2 seconds)
    AQ->>CORE: The setting is Everyone, so start receiving
    CORE-->>DROID: The iPhone becomes visible to Quick Share
    DROID->>CORE: The Android user picks the iPhone (connect, UKEY2 key exchange)
    Note over CORE,DROID: Both devices derive the same 4-digit confirmation code
    DROID->>CORE: What is about to be sent (names and sizes)
    CORE->>AQ: Consent needed (device name, code, items)
    AQ->>IOS: Create a stock AirDrop receive request
    IOS-->>U: Stock consent prompt, with the code after the sender name
    U->>IOS: Compare the code, then tap Accept
    IOS->>AQ: Accepted, with the folder to save into
    AQ->>CORE: Accept and save into that folder
    CORE->>DROID: Accepted
    DROID->>CORE: File data
    loop While data is being received
        CORE->>AQ: Progress
        AQ->>IOS: Progress of the stock receive request
    end
    CORE->>AQ: Finished, with the saved items
    AQ->>IOS: Complete the request with the saved items
    IOS-->>U: Stock AirDrop finishes the transfer as usual
```

- Quick Share reception runs only while the AirDrop receiving setting is Everyone. With Receiving Off or Contacts Only the tweak stops it. AirQuick does not implement Quick Share's contact verification, so it does not make the iPhone visible under Contacts Only.
- Nothing is accepted automatically. The tweak answers the Android device only after you tap Accept in the stock prompt and stock AirDrop has returned a folder to save into. A request with invalid file names or sizes is declined before any prompt is shown. A request is also declined when stock AirDrop does not return a valid folder.
- In the prompt, the sender is shown as the Android device's name followed by the code, in the form `<device name> (PIN: 1234)`.
- Received files are written into the folder that stock AirDrop returned. The tweak then reports the saved items to stock AirDrop, which finishes the transfer the same way as an AirDrop transfer. In the tests recorded on an iPhone 12 mini (iOS 17.0), files were saved in the Downloads folder of iCloud Drive, and a single photo was imported into Photos.

### Which network path is used

```mermaid
flowchart TD
    START["A Quick Share connection<br/>is needed (devices found<br/>over BLE or on the LAN)"]
    Q1{"Is the Android device<br/>reachable on a LAN that<br/>both devices are on?"}
    LAN["Wi-Fi LAN: data goes<br/>over that LAN"]
    BLE["The connection starts<br/>over BLE"]
    Q2{"Can the tweak reach<br/>AirQuickWiFiHelper?"}
    STAY["The transfer stays<br/>on BLE (far slower)"]
    ASK["Ask the Android device<br/>to create a transfer<br/>Wi-Fi network (5 GHz<br/>channels listed first,<br/>Android decides)"]
    JOIN["The helper finds and<br/>joins it (WPA-protected<br/>networks only)"]
    Q3{"Joined in time?"}
    FAIL["The attempt ends:<br/>choose the device again"]
    DATA["Data goes over the<br/>transfer Wi-Fi (the<br/>iPhone is off its<br/>usual Wi-Fi)"]
    RESTORE["Afterwards the helper<br/>rejoins the previous<br/>network and removes the<br/>temporary network entry"]

    START --> Q1
    Q1 -- "Yes" --> LAN
    Q1 -- "No" --> BLE
    BLE --> Q2
    Q2 -- "No" --> STAY
    Q2 -- "Yes" --> ASK
    ASK --> JOIN
    JOIN --> Q3
    Q3 -- "No" --> FAIL
    Q3 -- "Yes" --> DATA
    DATA --> RESTORE
```

- The devices find each other over BLE (Bluetooth Low Energy), and also on the LAN when both are on the same one. BLE can carry a connection as well, but slowly, so file data is moved to Wi-Fi whenever possible.
- If the Android device can be reached on a LAN that both devices are on, the data goes over that LAN.
- Otherwise the connection starts over BLE, and AirQuick asks the Android device to create a temporary Wi-Fi network for the transfer. Once `AirQuickWiFiHelper` has joined it, the data goes straight to the Android device over that network and does not pass through a relay on the internet. Moving a running connection to a faster link in this way is what Nearby Connections, the Google library that AirQuickCore uses, calls a bandwidth upgrade.
- Since 0.1.5 AirQuick tells the Android device which Wi-Fi channels the iPhone can join, listing 5 GHz channels first and 2.4 GHz channels after them. The Android device makes the final choice, so the transfer network can still be on 2.4 GHz. In one recorded test where neither device was connected to an existing Wi-Fi network, the Android device chose 2.4 GHz.
- While the transfer network is in use, the iPhone is off its usual Wi-Fi network. When the transfer ends, fails or is cancelled, the helper rejoins the network the iPhone was on before, or leaves Wi-Fi unconnected if it was not on one. The return to the previous network was confirmed in the tests recorded on an iPhone 12 mini (iOS 17.0). The helper relies on private Wi-Fi interfaces of iOS, so other iOS versions and jailbreaks need their own verification.
- The helper searches for the transfer network for up to 15 seconds and then waits up to 25 seconds to join it. If the switch to the transfer network is not completed in time, the attempt ends and you can choose the device again. If the tweak cannot reach the helper, only BLE is offered to the Android device and the transfer stays on BLE, which is far slower.

### Coexistence with normal AirDrop

AirQuick only adds to the stock AirDrop behaviour and leaves the rest as it is. Apple devices stay in the same list, and the tweak adds its own candidates next to them. Only a tap on a candidate that AirQuick added is passed to Quick Share; every other tap reaches the stock AirDrop code unchanged. Receiving from Apple devices is not altered either. Quick Share reception runs beside it in `sharingd` and shows its requests through the same stock prompt.

In the tests recorded on an iPhone 12 mini (iOS 17.0), a Mac and an Android device appeared in the same list with no extra buttons, and a small test file was transferred in all four directions. Sending to both devices from the same screen, one after the other, also worked in either order. Starting a Quick Share transfer while another transfer is still running has not been verified, so let one transfer finish before starting the next.

### What the 10-minute option changes

The stock 10-minute limit switches AirDrop receiving from Everyone back to Contacts Only. With "Disable 10min restrictions" on, AirQuick blocks that one switch inside `sharingd` and cancels the expiry timer that is still pending. Nothing else changes. The option does not select Everyone for you and does not rewrite the receiving setting, and a manual switch to Receiving Off or Contacts Only goes through the stock code as usual.

Turning the option off hands the expiry back to iOS, counted from the time Everyone was originally selected. If those 10 minutes have already passed, the setting returns to Contacts Only right away. The stock label "Everyone for 10 Minutes" in Settings stays as it is. The option extends how long the iPhone can be discovered; it does not skip the consent prompt for incoming transfers. If iOS does not have the expiry step that AirQuick expects, the hook is not installed and the stock behaviour remains.

On an iPhone 12 mini (iOS 17.0), it was confirmed that Everyone is kept for more than 11 minutes with the option on, and that the limit returns when the option is turned off.

### Safeguards of the Wi-Fi helper

`AirQuickWiFiHelper` runs as root, so what it does is kept narrow:

- It listens only on local UNIX sockets and opens no network port. For each connection it checks the caller's user ID and the path of the caller's executable as reported by the kernel, and it accepts only `sharingd` and the `AirDrop` extension. The tweak, for its part, checks that the socket is owned by root before it sends the Wi-Fi passphrase.
- A request carries only a network name (SSID), a passphrase and, optionally, a frequency. Types, lengths and characters are checked, and a request cannot carry a command or a file path.
- It joins only networks protected with WPA and refuses open networks. If a network with the same name is already saved on the iPhone, it refuses instead of overwriting the saved entry.
- It stays on the transfer network only while the socket connection is open. When the transfer ends, fails or is cancelled, or the process that made the request exits, the connection closes; the helper then rejoins the previous network and removes only the temporary entry it added.
- It does not write the network name, the passphrase or file contents to its log.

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
- **iPhone → Android:** open the Quick Share receive screen on the Android device, then pick it in the stock AirDrop screen from the iOS share sheet. Compare the 4-digit confirmation code and the shared content, then accept on the Android device.
- **Android → iPhone:** set AirDrop receiving to "Everyone for 10 Minutes", choose the iPhone in Android Quick Share, compare the confirmation code and content, and accept in the stock AirDrop prompt.

## Settings

Open Settings → AirQuick. The page follows the iOS language (English, Japanese or Simplified Chinese).

- **Disable 10min restrictions** (default off) — while on, choosing Everyone is not reverted after 10 minutes. The switch does not switch to Everyone by itself, and manual changes to Receiving Off / Contacts Only still apply. When turned off, the stock limit resumes from the original Everyone selection time. **While this is on, nearby devices can keep discovering the iPhone until you change the receiving setting.**
- **Quick Share device name** — the name used for Quick Share only; AirDrop and the system device name are unchanged. Up to 100 UTF-8 bytes without control characters; a blank or invalid name uses the system device name. Changes apply when no transfer is in progress.
- **Licenses** — at the bottom of the page. It opens a page with the AirQuick AGPLv3 license text and the third-party notices and licenses, read from the license files that the package installs under `/var/jb/usr/share/doc/com.yyyywaiwai.airquick/`.

## Limitations

- Quick Share reception works only while AirDrop receiving is set to Everyone; receiving over "Contacts Only" is not supported.
- Quick Share text and URL shares are limited to 4 MiB of UTF-8.
- Files to send are limited to 4 GiB in total, 64 MiB of free space is kept on the device, and loading an item from the sharing app times out after 30 seconds.
- Received files go to the directory that stock AirDrop provides; reception is refused if no valid destination is available.
- To send a folder, select it in Files, tap **Share → AirDrop** and choose the Android device. Subfolders are preserved, but hidden files and empty folders are skipped. We verified transfers in both directions between an iPhone 12 mini (iOS 17.0) and Android, including files with the same name in different subfolders.
- Video, contacts, Live Photos, mixed share types and other apps' file providers are unverified.

## Reporting problems

Install the separate **AirQuick Diagnostics** package (`com.yyyywaiwai.airquick.diagnostics`, a rootless deb on the same [Releases](https://github.com/yyyywaiwai/AirQuickTweak/releases) page), then:

1. Open the **AirQuick診断** (AirQuick Diagnostics) app on the Home Screen and start recording.
2. Reproduce the problem in the stock AirDrop screen.
3. Return to the app, stop, and share the single JSONL file — attach it to a [GitHub issue](https://github.com/yyyywaiwai/AirQuickTweak/issues) together with what you tried (direction, time, whether the file was actually saved on the other device).

No PC is needed. Recording is limited to 10 minutes / 8 MiB per session and does not store raw system logs, device names, UUIDs, MAC addresses, confirmation codes (PINs), file names or file contents. See [diagnostics/README.md](diagnostics/README.md) (Japanese) for details.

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

## License

Original work in AirQuickTweak is licensed under the [GNU Affero General Public License v3.0 (AGPL-3.0-only)](LICENSE). Third-party code and assets retain their respective licenses.

See [THIRD_PARTY_NOTICES.md](https://github.com/yyyywaiwai/AirQuickCore/blob/main/THIRD_PARTY_NOTICES.md); the binary package also ships the license texts under `/var/jb/usr/share/doc/com.yyyywaiwai.airquick/`, and the same files can be read on the device in Settings → AirQuick → Licenses. Quick Share and AirDrop are trademarks of their respective owners; this project is not affiliated with Google or Apple.
