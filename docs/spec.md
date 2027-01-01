# Bloodshot specification

Version 2.0, 31 December 2026\
Status: G0 checked on macOS; G1 and G2 in progress there. Most of what is described here has not been implemented yet.

## 1. Purpose and scope

Bloodshot is a tray app that keeps a computer awake. It can hold a power request, move the pointer or click, under rules the user chooses.

| Platform | Plan |
|---|---|
| macOS 15 or later, Apple Silicon | First release |
| Linux x86-64 and arm64, glibc 2.27 or later | Second release |
| Windows 10 and 11, x86-64 | Third release |
| Android 9 or later, arm64 | Zen mode only; working, not released (section 11) |
| iOS | Not planned: an app cannot keep the screen on from the background |
| FreeBSD, NetBSD, OpenBSD | Not planned: Blood has no BSD target |

Out of scope: accounts, servers, telemetry, drivers, installed privileged services and remote control.

Everything runs locally and stops when the process ends, except the closed lid option of section 7.1. Bloodshot does not promise to override a sleep the user asks for, a critical battery or an administrator's policy.

### 1.1 Terms

- **Session:** the period in which Bloodshot is actively keeping the computer awake.
- **Cycle:** one action inside a session, such as one burst of pointer movement.
- **Power request:** the system call that keeps the display on. macOS calls it an assertion, Linux an inhibitor.
- **Capability:** something an adapter can do on the current system, such as moving the pointer.
- **To validate:** expected from documentation or general knowledge, and not yet tested. Section 12 says when each item is tested.

## 2. Features

| ID | Feature | Stage |
|---|---|---|
| F01 | Tray icon with a menu; no Dock or taskbar entry | MVP |
| F02 | Main switch, saved between runs | MVP |
| F03 | Interval from 5 seconds to 24 hours | MVP |
| F04 | Send input only after the user has been idle for the whole interval | MVP |
| F05 | Standard mode: a short burst of pointer movement | MVP |
| F06 | Zen mode: power request only, no input | MVP |
| F07 | Click mode: left click at the current position | Full |
| F08 | Condition: CPU usage | Full |
| F09 | Condition: a removable, writable disk is connected | Full |
| F10 | Condition: an app whose name contains a term is running | Full |
| F11 | Condition: music is playing | Full |
| F12 | Pause on battery or when the screen is locked | MVP |
| F13 | Pause when a chosen app is in front | Full |
| F14 | Optional on-screen overlay | Full |
| F15 | Start at login | Full |
| F16 | Timed quit, after a chosen time or at a date up to 30 days ahead | MVP |
| F17 | About, help and update check | Release |
| F18 | Keep awake with the lid closed, on battery too | MVP on macOS |
| F19 | Open the system's battery charge limit | MVP on macOS |

**Availability varies by system.** The interface shows a feature the current system cannot support as unavailable, with the reason. It never fails silently.

## 3. Architecture

### 3.1 Layout

| Path | Responsibility |
|---|---|
| `package.blood`, `package.lock` | Manifest, pinned versions and FFI permissions |
| `src/main.blood` | Wires the services together |
| `src/core/config.blood` | Settings, defaults and validation |
| `src/core/policy.blood` | Pure decision from settings, snapshot and state |
| `src/core/session.blood` | State transitions; returns a list of effects to run |
| `src/core/scheduler.blood` | Deadlines and cancellation |
| `src/core/motion.blood` | Pointer path planning |
| `src/core/timed_quit.blood` | Quit deadline and remaining time |
| `src/platform/contract.blood` | The contract every adapter implements |
| `src/platform/macos/` | macOS adapter and its Objective-C bridge |
| `src/platform/linux/` | Linux adapter: shared parts, `x11/` and `wayland/` |
| `src/platform/windows/` | Windows adapter and its C bridge |
| `src/platform/android/` | Android adapter, its C glue and the Java app |
| `resources/`, `scripts/` | Icons, help, packaging |

Tests live next to the code in `*_tests.blood` files. The layout is a proposal, to be adjusted to what the pinned compiler expects.

Rules that keep later ports possible:

1. `src/core` never calls the system, reads a clock or names a platform.
2. Platform differences are expressed as capabilities, not as platform checks in the core.
3. X11 code stays apart from Linux-only code such as `/proc`, so another Unix could reuse it.

### 3.2 Platform contract

| Service | Operations |
|---|---|
| `Clock` | Monotonic time for cycles; continuous time, including sleep, for timed quit |
| `Capabilities` | What this system supports now, with a reason for anything unavailable |
| `Snapshot` | Lock state, power source, idle time, mouse buttons, pointer, displays, apps, disks, CPU, media |
| `Input` | Move, button down, button up |
| `Power` | Acquire and release the power request, reporting failures |
| `Settings` | Load and save validated settings |
| `Tray` | Icon, menu, status text |
| `Overlay` | Show, hide and position the overlay |
| `Autostart` | Read and change the real system state |

Capabilities: `can_hold_power`, `can_move_pointer`, `can_click`, `can_detect_idle`, `can_detect_lock`, `can_list_apps`, `can_detect_front_app`, `can_detect_media`, `can_show_overlay`, `can_autostart`.

Capabilities can change while the app runs, for example when the user revokes a permission. Every snapshot value also carries its sample time and whether it is known. An unknown value is never reported as false or zero.

### 3.3 Native bridges

Each platform gets a thin bridge in C, or in Objective-C on macOS, compiled through the `c_sources` field of the Blood manifest. Blood's own `ui` package uses the same technique on all three systems.

This replaces the earlier preference for calling AppKit directly through Blood's `objc` package. That package is marked `workspace-only` in Blood's catalog, and it would only help on one of the three systems.

A bridge only wraps native calls. Policy, state and scheduling stay in Blood.

1. Declare only the symbols that are needed; avoid broad wildcards.
2. Give every acquired object, observer and timer a matching release.
3. Convert strings explicitly with the documented FFI types.
4. Check every native return value before using it.
5. Remove callbacks before freeing the state they use.

### 3.4 State and event loop

There is one main thread, one event loop and one owner of the state.

| Platform | Main loop |
|---|---|
| macOS | `NSApplication` |
| Linux | A bridge loop polling D-Bus, X11 or Wayland, and timers |
| Windows | Win32 message loop with a hidden window |

1. The session is created in `main` and held in `std.hot`; callbacks receive an opaque handle.
2. A callback turns the native action into an event, borrows the session, computes the new state and gets back a list of effects.
3. Effects run only after the session has been returned, because a native call may trigger another callback.
4. If the session is still borrowed when an event arrives, the event is queued again, never dropped.
5. Notifications from other threads only forward an event to the main thread.
6. On quit, timers and observers are removed before the session is freed.

Stage G0 must prove this design, including whether the session type meets the requirements of `std.hot`.

## 4. Settings and state

### 4.1 Settings

| Field | Rule | Default |
|---|---|---|
| `schema_version` | Integer, with explicit migrations | 1 |
| `enabled` | Main switch | true |
| `interval_seconds` | 5 to 86,400 | 300 |
| `mode` | `Standard`, `Zen` or `Click` | `Zen` on the first run, then the last one chosen |
| `show_overlay` | Boolean | true, once available |
| `conditions` | CPU, disk, apps, media | All off; CPU threshold 20% |
| `pause_when_locked` | Boolean | true |
| `pause_on_battery` | Boolean | false |
| `pause_for_front_app` | List of terms | Off |
| `overlay_position` | Optional position and display | None |
| `check_updates` | Boolean | false |

- The fields, defaults and validation are shared; each platform stores them its own way. macOS uses the user defaults of `com.puzzlezle.bloodshot`. Linux uses a file in `$XDG_CONFIG_HOME` and Windows one in `%APPDATA%`, in a format to be decided.
- Where Bloodshot writes the file itself, it writes a temporary file and then renames it, so a crash cannot leave half a file.
- Each saved value is checked on its own: a missing or invalid one falls back to its default and the others are kept.
- On macOS, change a value by hand with the app closed and with its type, such as `defaults write com.puzzlezle.bloodshot interval_seconds -int 90`. Editing the file directly is not reliable, because macOS caches it.
- A valid change applies and is saved immediately. An invalid change shows an error and leaves the last valid value in force.
- An enabled filter with an empty list is invalid. It must not silently mean "always".
- Start at login is read from the system, not stored here. So is F18.
- Permissions, handles and running sessions are never saved.
- On first launch, the app explains the modes and permissions before it sends any input.

### 4.2 Session states

| State | Meaning |
|---|---|
| `Disabled` | Main switch off |
| `WaitingForCondition` | Conditions are on and none is met |
| `Paused(reason)` | An exclusion applies or the session is unavailable |
| `Active(mode)` | Keeping the computer awake; the power request is held, also while waiting for the user to be idle or for the next cycle |
| `PermissionRequired` | The mode needs a permission the user has not granted |
| `Unsupported(reason)` | The mode cannot work on this system |
| `Error(code)` | A failure prevents correct operation |
| `Quitting` | Cleaning up |

Timed quit is a separate field, not a state.

These must always hold:

- At most one input sequence and one power request exist at a time.
- The power request is held whenever the main switch is on and nothing pauses the app. Waiting for the user to be idle delays only the input: otherwise the display could turn off before the interval ends.
- No input is sent by a cancelled sequence.
- Every button down gets an attempted button up.

## 5. Policy

### 5.1 Order of decisions

```text
Pseudocode, not Blood

conditions_ok = no conditions enabled OR any enabled condition is true
blocked       = any enabled exclusion is true or unknown
can_run       = enabled AND mode supported AND permission granted
                AND conditions_ok AND NOT blocked
user_returned = idle_time < (now - last_cycle_start) - 2.9 s

if quit deadline passed:       clean up and quit
else if NOT can_run:           leave Active, show the reason
else:                          enter or stay in Active
    if user_returned:          user_away = false
    if idle_time >= interval:  user_away = true
    if the mode sends input AND user_away AND now >= next_cycle
       AND no mouse button is held:
                               run a cycle

enter Active: hold the power request, user_away = false
leave Active: cancel the sequence, release the power request, update the tray
run a cycle:  send the mode's input, last_cycle_start = now, next_cycle = now + interval
```

- Conditions combine with OR. Exclusions always win over conditions.
- A source that is costly or may need a permission, such as media or the list of apps, is queried only while an enabled rule uses it. The others are read in every mode.
- An unknown condition does not count as met, but another condition can still be. An unknown exclusion pauses the app and says why.
- `pause_when_locked` also covers a session that is inactive because another user is in front.
- "Unknown" means a failed read. A computer without a battery is on AC power, not unknown. A UPS that has taken over counts as a battery.
- An exclusion the system cannot support is shown as unavailable and counts as off.
- `user_away` is kept between cycles instead of reading the idle time alone: synthetic input can reset the system's idle counter.
- `next_cycle` starts as already due and survives leaving `Active`, so an exclusion that flickers cannot trigger early cycles.
- There is no option to send input while the user is active: the display stays on in every mode anyway, and the user's own input already counts as activity. This works on macOS, where the idle time can be read. It may not work on other systems, so it has to be evaluated on each one (section 15). Where `can_detect_idle` is false, Standard and Click are unavailable and Zen still works.

### 5.2 Timing

- Cycles use a monotonic clock. Changing the time or time zone has no effect.
- The state is checked every second while enabled, and again before each movement, so a lock or a held mouse button stops the input at once. CPU, disks and apps refresh at most every 4 s, and notifications are preferred where they exist.
- After sleep, at most one cycle runs, using a fresh snapshot. Missed cycles are not made up.
- Nothing polls at high frequency while the app is disabled.

### 5.3 Cancellation

Each sequence belongs to a generation number. Disabling the app, changing a setting, losing a permission, entering an exclusion or detecting the user's return raises that number. Every step checks the generation, the session and the mouse buttons again before sending input.

### 5.4 Telling the user from synthetic input

The 2.9 s window in `user_returned` is an approximation: it can miss real activity in that period. Where the system allows it, Bloodshot marks its own events to improve the result. It never records what the user types and keeps no input history.

## 6. Modes

All modes hold the power request while `Active`. If it fails, the app stops and shows an error in every mode, instead of sending input without keeping the display on. Turning the main switch off and on tries again.

### 6.1 Standard

- A cycle is one drop, 64 units high and 44 wide: 120 moves, 20 ms apart, in about 2.4 s, slow enough to be seen. The last move puts the pointer back where the user left it.
- The drop hangs from the pointer, or stands on it when there is no room below. Beside an edge, the part that does not fit is flattened.
- The outermost 2 units of a display are left alone, because the hot corners are there. A point that would fall there is moved inside.
- A burst ends when the pointer is more than 8 units away from the last move: the user took it. A whole idle interval is needed again. A slower movement of the user, or typing, does not end the burst.
- Without a display under the pointer, nothing is sent.
- Displays may change during a burst, and may sit to the left of or above the main one. Each move is checked again before it is sent.
- Where only relative movement is available, the planner emits offsets along the same drop.

### 6.2 Zen

Zen sends no input and must not ask for input permissions. Some programs watch input events rather than power requests and may still show the user as away; the help says so.

### 6.3 Click

- Never selected by default. The app explains that the click lands on whatever is under the pointer.
- Position, session and buttons are checked right before the click.
- The button is released about 10 ms later, using a timer rather than a blocking wait.
- If the action is cancelled in between, the release is still attempted.

No mode sends input to a session known to be locked or inactive, even when `pause_when_locked` is off. In that case the power request stays on in every mode.

## 7. Conditions, exclusions and timed quit

- **CPU:** busy time divided by total time across all logical processors, between two samples. The first sample is only a baseline, and a change in processor count resets it. The threshold is 10 to 90%, compared with `>=`. The interface also shows the equivalent number of busy processors, because 20% means different things on 4 and 32 cores.
- **Disk:** the volume must be both removable and writable. Failed metadata reads do not count.
- **Apps:** terms are separated by commas. Spaces, tabs and double quotes around a term are removed. Matching is by substring, ignoring case. The interface says whether it matches apps or all processes.
- **Media:** only "playing" counts. Bloodshot never opens a player to check it.
- **Timed quit:** stores a deadline on a clock that includes sleep. The remaining time is rounded up to the minute, and shown in seconds during the last one. Pauses do not stop it, turning the app off cancels it, and it is not restored after a restart. It quits even if the menu is open. The menu offers 30 minutes, 1, 2, 4 and 8 hours, and a dialog for a date and time up to 30 days ahead. A date is kept as the time left until it, so changing the system clock later does not move it. Choosing a time again starts over. It can only be chosen while the main switch is on, and it goes on after an error.

### 7.1 Closed lid

F18 turns off sleep for the whole system, not only for a closed lid.

- It is off until the user chooses it, and needs an administrator's password each time it is turned on. Turning it off needs none.
- It ends when the user turns it off or turns the main switch off, and when timed quit ends the app: a chosen end means that the computer may sleep again. Quitting by hand leaves it on, and so does a crash. The next run shows it checked and can turn it off without a password.
- While the app is closed, nothing on the screen shows that the computer will not sleep. The password dialog says that quitting does not turn it off.
- No pause ends it: a closed computer that must keep working on battery is its main use. For the same reason, `pause_on_battery` has no effect while it is on. `pause_when_locked` still applies, to the display and the pointer only. The password dialog warns about heat and battery use.
- The menu shows the system's own setting. When something else turned sleep off, Bloodshot leaves it alone unless the user chooses the item, which then asks for the password to turn sleep back on.
- It is unavailable on a computer without a lid.

## 8. Platform adapters

Native API choices are proposals to validate in the stages of section 12.

### 8.1 Overview

| Need | macOS | Linux | Windows |
|---|---|---|---|
| Power request | IOKit assertion | Desktop portal or `org.freedesktop.ScreenSaver` | `SetThreadExecutionState` |
| Pointer and click | CoreGraphics events | XTest on X11; remote desktop portal on Wayland | `SendInput` |
| Idle time | `HIDIdleTime` of IOKit | XScreenSaver extension on X11; depends on the desktop on Wayland | `GetLastInputInfo` |
| Tray | `NSStatusItem` | StatusNotifierItem over D-Bus | `Shell_NotifyIcon` |
| Lock state | Session dictionary | logind `LockedHint` | Session notifications |
| Battery | IOKit | UPower | `GetSystemPowerStatus` |
| CPU | Mach processor info | `/proc/stat` | `GetSystemTimes` |
| Running apps | `NSWorkspace` | `/proc` | Process snapshot |
| Front app | `NSWorkspace` | `_NET_ACTIVE_WINDOW` on X11; no general way on Wayland | `GetForegroundWindow` |
| Disks | Volume properties | UDisks2 | Drive type and volume information |
| Media | Music app | MPRIS | System media transport controls |
| Start at login | `SMAppService` | XDG autostart file | Per-user `Run` registry key |
| Continuous clock | `CLOCK_MONOTONIC_RAW` | `CLOCK_BOOTTIME` | `GetTickCount64` |

### 8.2 macOS

- **Permissions:** Standard and Click need permission to post events. Explain why before asking, and check again when the user returns from System Settings. Menu and settings stay usable without it, and Standard keeps the display on while it waits for the permission. Media detection may need Automation permission; ask only when that condition is turned on.
- **Checking the permission:** use `AXIsProcessTrusted`. On macOS 27.2.1, after the user granted access to the running app, `CGPreflightPostEventAccess` still answered no while `AXIsProcessTrusted` answered yes, and pointer moves worked without a restart. Granting and revoking it while the app runs both show in the menu without a restart.
- **Where the permission is:** System Settings > Privacy & Security > Device Control and Data Access on macOS 27.2.1. Other versions call it Accessibility.
- **Standard on a real system:** on macOS 27.2.1 with the packaged app and the 5-minute interval, with the movement used up to version 0.1.0, the pointer moved after 300 s without input, at most 14 units, and stayed still while the user was active.
- **Permission and builds:** an ad-hoc signature changes with every build, so macOS asks again after each one. `scripts/create-signing-certificate.sh` creates a local certificate once, and the builds signed with it keep the same identity.
- **Lock state:** the key that reports a locked screen, `CGSSessionScreenIsLocked`, is not a guaranteed public contract. Isolate it in the adapter:

| Reading | State |
|---|---|
| No dictionary, or a read error | Unknown |
| `kCGSessionOnConsoleKey` missing | Unknown |
| `kCGSessionOnConsoleKey` is false | Inactive |
| Locked key is 1 | Locked |
| Valid dictionary, on console, locked key missing or 0 | Unlocked |

A missing locked key means unlocked. Locking and unlocking the screen was tested on an Apple Silicon Mac running macOS 27.2.1: the reading changed to locked and back. Idle time kept counting while the screen was locked. With the packaged app, locking the screen paused the session, and unlocking it started a new one. The inactive state, with another user in front, has not been tested.

- **Idle time:** read the `HIDIdleTime` value of IOKit, which needs no permission. It is not a guaranteed public contract, so a missing value is reported as unknown. `CGEventSourceSecondsSinceLastEventType` is not used: with the user active on macOS 27.2.1, it reported up to 1.8 s more idle time, sampled over 25 s.
- **Synthetic input:** on macOS 27.2.1, Bloodshot's own moves reset both `HIDIdleTime` and the CoreGraphics idle times, with every event source and tap tried (private, combined or HID source; HID or session tap; 3 moves each). One process resets `HIDIdleTime` at most once every 5 s, so a move that leaves it alone proves nothing.
- **The window for its own input:** in 8 bursts of the movement used up to version 0.1.0, `HIDIdleTime` never showed an input later than 0.01 s after the start of the burst, so the longer window of section 5.1 also holds. The CoreGraphics idle time went up to 0.47 s after it, in bursts that took about 0.5 s. The drop was measured once, with the packaged app and the 1-minute interval: after 60.9 s without input, the pointer made 120 moves, at most 64 units away, and came back to the exact starting point.
- **Checking the readings:** `blood run bloodshot.probe.main` prints idle time, lock state and power source once a second for a minute. `blood run bloodshot.pointer_probe.main` moves the pointer 5 units and back; the program that starts it needs the permission.
- **Coordinates:** use CoreGraphics coordinates throughout and convert only when calling AppKit.
- **Power source:** `IOPSGetProvidingPowerSourceType`, which needs no permission. On macOS 27.2.1 with the packaged app, unplugging the Mac paused the session and released the power request, and plugging it back in resumed it.
- **Closed lid:** `pmset -a disablesleep 1`, which only root can run and Apple does not document. macOS saves the setting, so it survives a restart. `osascript` shows the password dialog and starts a script as root; nothing is installed. The script keeps running after the app quits, and turns sleep back on within about a second of losing its flag file, in `~/Library/Caches/com.puzzlezle.bloodshot`, or when the system asks it to end, as in a restart. If it is killed or the power is cut, the setting may stay on; turning it off then takes a second click, which asks for the password. `SleepDisabled` and `AppleClamshellState` of `IOPMrootDomain` can be read without root. Set by hand on an Apple Silicon Mac running macOS 27.2.1, the setting kept it awake with the lid closed and on battery. With the packaged app on the same Mac, turning it on asked for the password, turning it off did not, the Mac stayed awake with the lid closed and on battery, and the setting stayed on after quitting and was turned off from the next run. A restart and a failed change have not been tested with the real `pmset` yet.
- **Charge limit:** the menu item only opens System Settings > Battery, where macOS 26.4 or later offers a limit from 80 to 100% on Apple Silicon. Bloodshot does not set it: no public API was found, and writing to the power controller needs root and reportedly stopped working in macOS 27.
- **Clock for timed quit:** `CLOCK_MONOTONIC_RAW`, which goes on during sleep, unlike the `CLOCK_UPTIME_RAW` of the cycles. With the packaged app on macOS 27.2.1, timed quit ended the app and turned the closed lid option off. It has not been tested after a real sleep.
- **App Nap:** hold an activity token while the main switch is on, also during a pause, so that the app notices promptly when the pause ends. The token still lets the computer sleep.

### 8.3 Linux

Two separate questions decide what works: the display server (X11 or Wayland) and the desktop environment. The adapter detects capabilities at run time instead of assuming them from the desktop's name.

| | X11 | Wayland |
|---|---|---|
| Zen | Supported | Supported where the portal or ScreenSaver service exists |
| Standard and Click | Supported | Only where the remote desktop portal exists and the user agrees |
| Idle time, which Standard and Click need | Supported | Depends on the desktop |
| Front app | Supported | Generally unavailable |
| Overlay | Supported | Position cannot be controlled in general |

- Do not use `uinput` to get around Wayland: it needs elevated permissions and bypasses the user's consent.
- GNOME usually needs an extension to show tray icons. If no tray host exists, the app must say so and remain controllable, for example by launching it a second time.
- Prefer talking to services over D-Bus. Optional libraries must not prevent the app from starting.

### 8.4 Windows

- `SetThreadExecutionState` applies to the calling thread, so it is always called from the main thread. According to Microsoft's documentation, it does not stop the screen saver, so G1 must find out how Zen behaves when one is enabled.
- `SendInput` cannot reach windows running with higher privileges. Do not ask for administrator rights to avoid this.
- Declare per-monitor DPI awareness, so coordinates are correct with mixed scaling.
- Add the tray icon again when Explorer restarts.
- Blood's Windows support is experimental, so test the bridge there from the start rather than at the end.

## 9. Interface

- **Menu:** status with its reason, main switch, closed lid, mode, interval presets, pauses, charge limit, timed quit, settings, about, help, check for updates, quit.
- **Icon:** an open eye while keeping the computer awake, a half-closed one while paused, and a crossed-out one when off or failed.
- **Settings:** the MVP uses the tray menu; other values can be set in the saved settings. A settings window follows in G3. The first option to evaluate is Blood's `ui` package, which covers all three systems; on Linux it needs a Vulkan driver and extra libraries, so it must not become a requirement for the tray app.
- **Accessibility:** state is never shown by color alone. Everything works from the keyboard. Animations respect the reduced motion setting.
- **Overlay:** optional and draggable, never takes focus, disappears at once when turned off, and returns to a visible display if its own is removed.
- **Language:** the first releases are in English. Keep interface text in one place so it can be translated.
- **Single instance:** a second launch brings up the running app.

## 10. Build, releases and license

### 10.1 Toolchain

- Blood is pinned to 0.0.30 by the `toolchain` field of `package.blood`. Commit `package.lock` once there are dependencies.
- Blood is an early pre-alpha, so upgrading the compiler is a separate task with its own tests.
- On macOS, install the compiler with `brew install anomalyco/tap/blood`. Homebrew may install a newer version, and a newer version may refuse an older pin.
- Continuous integration builds and tests the core and each adapter on macOS, Linux and Windows machines. A platform without a passing run is not announced as supported.

### 10.2 Packages

| Platform | Package | Notes |
|---|---|---|
| macOS | `Bloodshot.app` in a disk image, inside a zip that keeps the icon of the image | Developer ID signature and notarization; `LSUIElement` set |
| Android | `.apk` | See section 11.4 |
| Linux | `.tar.gz` first | Flatpak and distribution packages later |
| Windows | `.zip` first | Unsigned builds may trigger a SmartScreen warning |

- Releases follow semantic versioning and are published from a tag, with checksums, next to the matching source.
- Binaries are never committed to the repository. Signing secrets stay out of it too.
- App stores are not planned: their terms may conflict with the GPL.
- The bundle identifier is `com.puzzlezle.bloodshot`. Do not change it after a release: macOS ties permissions to it.
- Local builds use `com.puzzlezle.bloodshot.dev`, so their permissions and settings stay apart from those of an installed release. With a single identifier, macOS refuses the accessibility permission given to one signature when the app runs with the other.
- `scripts/build-macos-app.sh` builds `dist/Bloodshot.app` for local use only, signed with a local certificate or ad hoc.
- `scripts/release-macos-app.sh` builds the signed disk image, in its zip, and the checksum. With `--notarize` it also sends the image to Apple, and only from a clean working tree. It publishes nothing.

### 10.3 Updates

**Check for Updates…** asks the GitHub API for the latest release over HTTPS, only when the user chooses it, and offers to open the releases page. A check by itself, at most once every 24 hours and off by default, may come later. Nothing is downloaded or installed automatically.

### 10.4 License and origin

Bloodshot is distributed under GPL-3.0-or-later. `README.md` and the About window list the apps that inspired it, such as Jiggler.

Up to version 0.1.0, the pointer movement of the Standard mode was adapted from Jiggler, Copyright (c) 2021 Ben Haller, GPL-3.0-or-later. Section 6.1 describes the design that replaced it.

- Every source file starts with a short copyright and license notice.
- Every package includes the license, the credit and the notices of its dependencies.
- Bloodshot uses its own name, text and icon.

Main differences from the original: it runs on several systems, CPU usage covers all processors, unknown exclusions pause the app, timed quit counts sleep and does not wait for menus, and the overlay position is always restored.

## 11. Android

The Android app shares `src/core` and covers Zen only: a Quick Settings tile and a small screen that keep the display on, with timed quit and pauses. A widget for the home screen has the same switch. Pointer movement and clicks are out of scope: they would need an accessibility service, which Google Play restricts. The lid option does not apply.

### 11.1 Structure

- **Separate package:** `scripts/build-android-app.sh` copies the core and the adapter into a temporary Blood package. A single package cannot hold both, because the macOS bridge has no Android counterpart to link against.
- **Direction of the calls:** Java delivers each event with its readings, and the adapter returns the effects as lines of text. Blood never calls Java. All calls run on the main thread.
- **Session:** it lasts from turning the app on to turning it off. Only the options are saved.
- **Java layer:** the service carries out the effects, and the tile and the screen only send events. There are no dependencies and no Gradle project.

### 11.2 Behavior

- **Keeping the screen on:** the app raises the screen timeout of the system to the longest value, about 24 days, and puts the previous value back when it pauses or turns off. It requires the permission to modify system settings, which the user grants in the system settings.
- **Putting the timeout back:** the previous value is saved before the change. If the app is killed, it is put back as soon as the process starts again: by the system, after an update, after a restart of the device, or when the app or its tile is shown. Android can skip the notice of an update, as it did once on the Galaxy A36, and then the last case applies. A removed or force-stopped app cannot do it, so the timeout then stays long until the user changes it. The app says so.
- **Timeout changed by the user while on:** the new value becomes the one to put back, and the screen stays on.
- **Why not an invisible window:** the first version used one, over the other apps. Android hides such windows in the system settings and in apps that ask for it, and the screen turned off there.
- **Why not a wake lock:** it needs no permission from the user, but Samsung's Android 13 marked it as abuse after 9 seconds and let the screen turn off.
- **Lock screen:** the app always pauses while the device is locked or the screen is off. The power button works as usual.
- **Permission removed while on:** the app reports the error. The timeout can only be put back once the permission returns.
- **Low battery:** the app pauses at 15% or less while no charger is connected, unless the option is turned off. It is on by default, and resumes with the charger.
- **Timed quit:** also offers 5 and 15 minutes, which the computer apps do not.
- **Device turned off while on:** the app turns off first, and puts the timeout back.
- **Widget:** one tap turns the app on or off. It is 48 dp high, like the Google search bar, because a row of the home screen can be more than twice as tall, and only its width can be changed. Recent Samsung home screens draw widgets smaller, so the app asks for more height there. Without the permission, the tap opens the app.
- **Notification:** Android requires one while the service runs. It shows the status and has a button to turn the app off.
- **Restart:** the app stays off after a restart of the device, or if the system ends it.

### 11.3 Results

Checked on 1 January 2027 on a Galaxy A12 (Android 12), a Galaxy Tab S7 (Android 13) and a Galaxy A36 (Android 17), with a screen timeout of 15 seconds:

- The screen stays on, also on the password screen of the system settings, where the invisible window failed.
- The timeout returns after a pause on battery, after turning off, with the power button, after the app is killed, and once a removed permission is given back.
- A timeout chosen while the app is on is the one that returns.
- The app resumes after an unlock, checked on the A12 and the Tab S7.
- After a restart while on, the timeout is back before the app runs again, and the app is off: checked on the A12.

Checked with the first version, before the change from the window to the timeout: the button in the notification, and **Add to Quick Settings** on the A36.

The same devices also passed these checks: the pause at 15% with a simulated charge, a timed quit of 5 minutes up to its start, and the widget, added from the app and tapped. The tap without the permission was checked on the A36 and the A12.

The signed package of version 0.2.0 was installed with `adb` on the A12 and the Tab S7, and from a file, with My Files, on the A36. There, Google Play Protect asked to scan the app, found it safe and let the installation continue. The permission to modify system settings was not blocked, and the app, the tile and the widget worked.

Not checked yet: turning the device off without a restart, Android 9 to 11, devices of other makers, hours of continuous use, the end of a timed quit on a device, and a request to turn on from the lock screen.

### 11.4 Distribution

- The package is published on GitHub Releases, next to the one for macOS and with the same version, because the update check of the macOS app reads the latest release of the repository.
- `scripts/build-android-app.sh` builds `dist/Bloodshot.apk` for local use only, signed with the debug key that Android tools share.
- `scripts/release-android-app.sh` builds the package of a release and its checksum, only from a clean working tree. It publishes nothing.
- `scripts/create-android-key.sh` creates the key of the releases, once. Every later version must be signed with the same one, so the file and its password need a copy outside the Mac that builds them. Neither belongs in the repository.
- A package with one key cannot update an app installed with the other.

## 12. Stages

| Stage | Deliverable | Done when |
|---|---|---|
| G0: feasibility | On all three systems: tray icon, one menu action, one timer, a power request and a clean quit | The checks below pass on each system |
| G1: input and state | Pointer movement, idle time, lock state, permissions | The "to validate" items of section 8 have recorded results, on X11 and Wayland too |
| G2: core and MVP | Policy, Standard, Zen, exclusions, timed quit, settings | Core tests pass; the macOS app has no leftover effects after being turned off |
| R1: macOS release | Signed package, help, credits | Section 13 passes on macOS |
| R2: Linux release | MVP on X11 and Wayland | Section 13 passes on GNOME and KDE |
| R3: Windows release | MVP on Windows | Section 13 passes on Windows 10 and 11 |
| G3: full features | Click, all conditions, front app, overlay, start at login, settings window, pointer distance | Each feature is tested, or marked unavailable, per system |
| A1: Android release | Zen, tile, widget, timed quit, pauses | The checks of section 11.3 pass on the signed package |

G0 checks, per system:

1. It builds from a clean checkout and starts from the desktop, not only from a terminal.
2. A menu action and a timer change the same session and update the tray.
3. The timer keeps firing while the menu is open.
4. An event that arrives during another callback is not lost.
5. The power request is visible in the system's own tools and disappears on quit.
6. Quitting removes the timer, the callbacks and the tray icon in that order.

If a system fails G0, record the compiler version, a minimal example and the alternatives. The other systems continue.

## 13. Testing

### 13.1 Core

These tests use a simulated clock, simulated snapshots and a fake effect runner.

| Case | Expected |
|---|---|
| No conditions enabled | Eligible, subject to exclusions and timing |
| One condition false, another true | Eligible |
| One condition unknown, another true | Eligible |
| All conditions false | No action, no power request |
| Enabled exclusion unknown | Paused, with a reason |
| Exclusion turns on and off before the next cycle | No early cycle |
| Idle counter reset by synthetic input | The next cycle still runs on time |
| User returns during a session | No input until a whole idle interval passes again; power request kept |
| Button held, `Active` | No input; power request kept |
| Timer fires exactly at the deadline | One cycle |
| Timer several intervals late | One cycle |
| Settings changed during a burst | Old sequence cancelled |
| No display under the pointer | Nothing sent |
| Click cancelled after button down | Button up attempted, no second click |
| Turned off twice | Released once, no error |
| Quit deadline passed | Quits before any new action |
| System time changed | Timed quit unaffected |
| Capability lost while active | Leaves `Active`, shows the reason |
| Mode unsupported on this system | `Unsupported`, no input |

Properties to check with random input: every point is inside a display, a cancelled sequence never sends input, and turning the app off leaves nothing held.

### 13.2 On real systems

- Test the packaged app: first launch, permission denied, granted and revoked, sleep and wake, lock, user switching, battery and AC.
- Test several displays, including one to the left and one above, with different scaling, and one unplugged during a burst.
- Record the exact system version, desktop and display server for every run.

### 13.3 Quality targets

These are goals, not measurements.

- No input after a cancellation has been processed.
- No busy waiting and no blocking waits on the main thread.
- Average CPU below 1% of one core over 60 s while waiting.
- No steady growth in memory, handles or timers over an 8-hour run.

## 14. Risks

| Risk | Response |
|---|---|
| Blood changes in incompatible ways | Pin the version; keep the bridges thin |
| Wayland blocks input or idle detection | Ship Zen everywhere; enable the rest by capability |
| No tray on some Linux desktops | Detect it and provide another way to control the app |
| Windows support in Blood is experimental | Start in G0; it can slip without delaying the others |
| Three interfaces cost too much | Menu first; one shared settings window later |

## 15. Open decisions

1. Default CPU threshold: 20% is provisional.
2. Settings file format on Linux and Windows.
3. Settings window: Blood's `ui` package or native controls.
4. Whether to pay for Windows code signing.
5. Linux distributions and desktop versions to test.
6. Idle time on Linux and Windows: evaluate on each system, and on each supported Linux desktop, whether it can be read reliably and whether synthetic input resets it. If it can't, decide there whether Standard needs an option to send input all the time.

## 16. References

- [Blood](https://blood-lang.org/)
- [Blood build targets](https://github.com/anomalyco/blood/blob/dev/docs/targets.md)
- [Blood FFI guide](https://github.com/anomalyco/blood/blob/dev/docs/guide/ffi.md)
- [Blood on Windows](https://github.com/anomalyco/blood/blob/dev/docs/windows-bootstrap.md)
- [Semantic Versioning](https://semver.org)
