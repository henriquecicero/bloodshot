<div align="center">
  <img src="resources/icon/app-icon.svg" alt="Bloodshot icon" width="160">
  <h1>Bloodshot</h1>
  <p>An app that keeps the screen on, for macOS and Android, written in <a href="https://blood-lang.org/">Blood</a>.</p>
</div>

Bloodshot keeps the display on during reading, presentations and long tasks. On the Mac, the app lives in the menu bar, and an optional mode also draws a small drop with the pointer when the Mac is idle.

## Features

### macOS

- **Zen:** keeps the display on. The pointer is never moved, and no permission is required.
- **Standard:** also draws a small drop with the pointer after a period without input, from 1 minute, and stops when the pointer is moved.
- **Lid closed:** keeps the Mac awake with the lid closed, even on battery.
- **Pauses:** optional pauses while the screen is locked or the Mac is on battery.
- **Quit After:** quits after a while, or at a date and time.
- **Battery charge limit:** opens the corresponding macOS setting.
- **Private:** no account and no tracking. The internet is used only for update checks requested from the menu.

**Bloodshot Help**, in the menu of the app, describes each option.

> [!WARNING]
> A closed Mac that stays awake can overheat in a bag and drain the battery. Turn off **Keep Awake with the Lid Closed** before transporting the Mac: quitting Bloodshot leaves the option on.

### Android

- **One tap:** a Quick Settings tile and a widget turn the app on and off.
- **Pauses:** optional pauses on battery, or when the battery is low.
- **Turn off after:** from 5 minutes to 8 hours.
- **Restores the screen timeout:** the previous value returns when the app pauses, turns off or stops, and when the device restarts.
- **Private:** no account, no tracking and no internet permission.

## Requirements

- **macOS:** macOS 15 or later, on a Mac with Apple Silicon
- **Android:** Android 9 or later, on a 64-bit ARM device

## Install

### macOS

1. Download the zip file from the [latest release](https://github.com/henriquecicero/bloodshot/releases/latest) and open the file.
2. Open the disk image and drag Bloodshot to Applications.
3. Open Bloodshot from Applications. The eye in the menu bar opens the menu.

The app is signed and notarized by Apple.

### Android

1. On the device, download the `.apk` file from the [latest release](https://github.com/henriquecicero/bloodshot/releases/latest) and open the file.
2. Allow the browser or the file manager to install apps, if Android asks.
3. Open Bloodshot and allow **Modify system settings**. The app uses the permission only to change the screen timeout.

## Build from source

The build requires the Xcode Command Line Tools and [Blood](https://blood-lang.org/), a programming language in early development. The project is pinned to version 0.0.28, and Blood offers to download that version if a different one is installed.

```sh
brew install anomalyco/tap/blood
git clone https://github.com/henriquecicero/bloodshot.git
cd bloodshot
./scripts/build-macos-app.sh
open dist/Bloodshot.app
```

The Android app requires JDK 17 and the Android SDK with the platform, build tools and NDK named in the script. The package is signed with a debug key, so an installed release has to be removed first:

```sh
./scripts/build-android-app.sh
adb install dist/Bloodshot.apk
```

macOS ties the Standard mode's permission to the app's signature. To keep the permission between builds, run `./scripts/create-signing-certificate.sh` once before building.

To check changes:

```sh
blood check
blood test
blood lint
```

The app is written in Blood. The parts that talk to macOS are in Objective-C, and those that talk to Android are in Java and C. The design is in the [specification](docs/spec.md), which also covers what is planned for Linux and Windows.

## License

Copyright (C) 2026 Henrique Cícero

Licensed under the [GNU General Public License v3.0 or later](LICENSE).

## Credits

The disk image shows the [Blood](https://blood-lang.org/) logo, Copyright (c) 2026 Anomaly. The MIT license of Blood is in the [third-party notices](THIRD-PARTY-NOTICES.md).

### Inspired by

- macOS: [Jiggler](https://github.com/bhaller/Jiggler)
- Android: [Keep Screen On](https://github.com/elastic-rock/KeepScreenOn), [KeepOn](https://github.com/twentynine78/KeepOn), [Caffeinate](https://github.com/abdalmoniem/Caffeinate), [Caff](https://f-droid.org/en/packages/cc.goll.caff/) and [Robusta](https://github.com/davidtakac/robusta)
