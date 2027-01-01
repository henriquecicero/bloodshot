<div align="center">
  <img src="resources/icon/app-icon.svg" alt="Bloodshot icon" width="160">
  <h1>Bloodshot</h1>
  <p>A macOS menu bar app that keeps the Mac awake, written in <a href="https://blood-lang.org/">Blood</a>.</p>
</div>

Bloodshot keeps the display on during reading, presentations and long tasks. An optional mode also moves the pointer slightly when the Mac is idle.

## Features

- **Zen:** keeps the display on. The pointer is never moved, and no permission is required.
- **Standard:** also moves the pointer after a period without input, from 1 minute, and stops when input resumes.
- **Lid closed:** keeps the Mac awake with the lid closed, even on battery.
- **Pauses:** optional pauses while the screen is locked or the Mac is on battery.
- **Quit After:** quits after a while, or at a date and time.
- **Battery charge limit:** opens the corresponding macOS setting.
- **Private:** no account and no tracking. The internet is used only for update checks requested from the menu.

**Bloodshot Help**, in the menu of the app, describes each option.

> [!WARNING]
> A closed Mac that stays awake can overheat in a bag and drain the battery. Turn off **Keep Awake with the Lid Closed** before transporting the Mac: quitting Bloodshot leaves the option on.

## Requirements

- macOS 15 or later
- A Mac with Apple Silicon

## Install

No release is available yet. Releases will be published on the [releases page](https://github.com/henriquecicero/bloodshot/releases). Until then, build the app from source.

## Build from source

The build requires the Xcode Command Line Tools and [Blood](https://blood-lang.org/), a programming language in early development. The project is pinned to version 0.0.28, and Blood offers to download that version if a different one is installed.

```sh
brew install anomalyco/tap/blood
git clone https://github.com/henriquecicero/bloodshot.git
cd bloodshot
./scripts/build-macos-app.sh
open dist/Bloodshot.app
```

macOS ties the Standard mode's permission to the app's signature. To keep the permission between builds, run `./scripts/create-signing-certificate.sh` once before building.

To check changes:

```sh
blood check
blood test
blood lint
```

The app is written in Blood, and the parts that talk to macOS are in Objective-C. The design is in the [specification](docs/spec.md), which also covers what is planned for Linux and Windows.

## License

Copyright (C) 2026 Henrique Cícero

Licensed under the [GNU General Public License v3.0 or later](LICENSE).

## Credits

- Modified reimplementation (2026) in [Blood](https://blood-lang.org/) of [Jiggler](https://github.com/bhaller/Jiggler), Copyright (c) 2021 Ben Haller, GPL-3.0-or-later.
- The icon is a drawing of the eye of Kakashi Hatake, from Naruto, by Masashi Kishimoto. The marks of the iris are adapted from [Sharingan Triple.svg](https://commons.wikimedia.org/wiki/File:Sharingan_Triple.svg) (CC0).
