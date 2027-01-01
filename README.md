<div align="center">
  <img src="resources/icon/app-icon.svg" alt="Bloodshot icon" width="160">
  <h1>Bloodshot</h1>
  <p>A macOS menu bar app that keeps your Mac awake, written in <a href="https://blood-lang.org/">Blood</a>.</p>
</div>

Bloodshot keeps the display on while you read, present or wait for a long task. If you want, it also moves the pointer a little while you are away.

## Features

- **Zen:** keeps the display on. It never touches the pointer and needs no permission.
- **Standard:** also moves the pointer when you have been away for 1 minute or more, and stops when you come back.
- **Lid closed:** keeps the Mac awake with the lid closed, even on battery.
- **Pauses:** stops while the screen is locked or the Mac is on battery, if you choose.
- **Quit After:** quits after a while, or at a date and time.
- **Battery charge limit:** opens the macOS setting for it.
- **Private:** no account and no tracking. It uses the internet only when you check for updates.

Each option is explained in **Bloodshot Help**, in the app's menu.

> [!WARNING]
> A closed Mac that stays awake can get hot in a bag and run out of battery. Turn off **Keep Awake with the Lid Closed** before you put it away: quitting Bloodshot leaves it on.

## Requirements

- macOS 15 or later
- A Mac with Apple Silicon

## Install

There is no release yet. When there is one, it will be on the [releases page](https://github.com/henriquecicero/bloodshot/releases). Until then, build it from source.

## Build from source

You need the Xcode Command Line Tools and [Blood](https://blood-lang.org/), a programming language in early development. The project is pinned to version 0.0.28, and Blood offers to download it if yours is different.

```sh
brew install anomalyco/tap/blood
git clone https://github.com/henriquecicero/bloodshot.git
cd bloodshot
./scripts/build-macos-app.sh
open dist/Bloodshot.app
```

macOS ties the Standard mode's permission to the app's signature. To keep the permission between builds, run `./scripts/create-signing-certificate.sh` once before building.

To check your changes:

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
