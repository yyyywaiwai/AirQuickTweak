# Changelog

## 1.0.0

- Added support for sending and receiving via Quick Share on Samsung Galaxy devices.
- Documented the AirQuick license (AGPL-3.0-only) in Settings.
- Advertises the Nearby Sharing Fast Initiation beacon while looking for devices, to wake idle Android receivers such as Samsung Galaxy so they can be found.
- Fixed a crash when the BLE connection is closed during the switch to Wi-Fi, and stopped requesting upgrade mediums that are not allowed.
- Added a "Third-party licenses" page, opened from the bottom of the settings page, that shows the license files installed with the package.
- The settings page is now localized in Japanese and Simplified Chinese.

## 0.1.15

- Fixed Android devices not being discoverable off the local network on iOS 15: on iOS 15 only, the installer adds a Bluetooth permission record for the AirDrop extension if none exists. Existing permission settings are not overwritten, and a record added by this package is removed on uninstall or downgrade if unchanged.

## 0.1.14

- Fixed the package build so it now stops when the bundled core binary, package version, Swift sources or SDK inputs do not match the build, instead of shipping a stale communication library.

## 0.1.13

- Fixed iPhones running AirQuick not finding each other off a shared LAN: peer-to-peer is enabled on the Nearby Wi-Fi LAN Bonjour browser, listener and connections.
- Fixed BLE advertisement retrieval: it now falls back to GATT when L2CAP cannot deliver the advertisement, empty GATT reads are retried, and Apple-format local-name advertisements are no longer hidden by empty or unrelated service data. Advertisement retrieval during a send uses a separate BLE central so discovery does not disturb the transfer.
- Discovery start failures are retried while receiving or discovery is still requested.
- Windows compatibility: includes the attachment ID / payload ID handling and the normalization of UTF-8 file names and root-relative folders.
- Restored `Conflicts` / `Replaces` so the old `dev.airquick` package cannot coexist with this one.

## 0.1.12

- Unified Quick Share candidate icons across iOS versions: the dedicated iOS 17+ screen now gets the same device icon as iOS 15/16.

## 0.1.11

- Fixed the progress display stalling near the end of a completed transfer.
- Fixed a rejected, unrelated send closing the in-progress transfer Wi-Fi connection.

## 0.1.10

- Updating the package now terminates `sharingd` and `AirDrop` so the new version is loaded on their next start; this fixed incoming requests not reaching the transport after an update on iOS 15.

## 0.1.9

- Fixed received transfers stalling while waiting for consent: consent and cancel are now also obtained from the normal receive delegate, without depending on the Classroom XPC connection.

## 0.1.8

- Fixed a race that discarded the receive result when the peer disconnected while the received data was being verified for saving.

## 0.1.7

- Quick Share send progress is now wired to the stock AirDrop progress UI where supported; screens without a supported path fall back to status text on the candidate name.

## 0.1.6

- Added a Settings → AirQuick pane (PreferenceLoader) with the optional "Disable 10min restrictions" switch for the AirDrop Everyone limit.

## 0.1.5

- The transfer Wi-Fi network is now asked for a 5 GHz channel first.
- The Wi-Fi helper now recovers automatically after a transient socket loss.

## 0.1.3

- Wi-Fi scanning now checks the channel the Android device advertises first, and retries the same transfer network within the 15-second deadline instead of timing out.
- Fixed a BLE EOF after switching networks, and a race where a stale stream's close notification closed the next connection.

## 0.1.2

- When the devices share no LAN, the transfer now upgrades automatically from BLE to the transfer Wi-Fi network the Android device creates.
- Fixed the initial connection retry, request release after failure or cancel, scan resumption, and file races and timeouts during the switch.
- Fixed transfers of several hundred MB failing midway: Nearby temporary data is now released per chunk so the AirDrop extension stays under its memory limit.
- Fixed a crash right after consent with Japanese device names and Wi-Fi frames being read as BLE, and allowed initial connections over BLE and Wi-Fi LAN.

## 0.1.1

- Fixed the native backing needed by synthesized AirDrop candidates, and SDK disconnect-target, delegate cleanup and empty-disconnect issues reported from an iPhone 8.

## 0.1.0

- Quick Share candidates appear in the stock AirDrop screen through a unified UUID notification path; the earlier fixed-position selection approach was removed.
