<p align="center">
  <img src="assets/logo.svg" width="160" alt="KeyLight logo">
</p>

<h1 align="center">KeyLight</h1>

<p align="center">
  <strong>Control your MacBook's keyboard backlight with ⌘F1 / ⌘F2.</strong><br>
  A ~50 KB background agent that replaces the usual Karabiner-Elements rule.
</p>

<p align="center">
  <a href="https://github.com/ShivamHimatsingka/KeyLight/releases/latest"><img src="https://img.shields.io/github/v/release/ShivamHimatsingka/KeyLight" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-11%2B-blue" alt="macOS 11+">
  <img src="https://img.shields.io/badge/RAM-~2.5%20MB-brightgreen" alt="~2.5 MB RAM">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ShivamHimatsingka/KeyLight" alt="MIT license"></a>
</p>

| Shortcut | Action |
|---|---|
| **⌘ F1** | Keyboard backlight down |
| **⌘ F2** | Keyboard backlight up |
| **Hold** either | Keep stepping, like the volume keys |

Recent MacBooks dropped the dedicated keyboard-brightness keys. The common fix
is Karabiner-Elements, which installs a driver extension and a virtual keyboard
and runs about six background processes for a single shortcut. KeyLight does
the one job in one small process.

## Why KeyLight

- **Tiny.** One process using about 2.5 MB of memory and 0% CPU at rest. The
  binary is about 50 KB of plain C.
- **No driver, no virtual keyboard, no menu-bar icon.** It runs as a launchd
  agent and starts at login.
- **Your typing never touches it.** It only listens for media and brightness
  key events. Ordinary keystrokes never wake it.
- **Native feel.** It sends macOS's own keyboard-illumination key, so you get
  the system brightness HUD and normal step sizes.
- **Smooth hold-to-repeat.** A tap moves one step. Holding repeats after
  0.3 s at about 16 steps per second, so a full sweep takes about a second.

## Install

### Option A: prebuilt release

1. Download `KeyLight-x.y.z.zip` from the
   [latest release](https://github.com/ShivamHimatsingka/KeyLight/releases/latest)
   and unzip it.
2. In Terminal, run the installer from the unzipped folder:
   ```sh
   cd ~/Downloads/KeyLight-1.0.0
   ./install.sh
   ```
3. When System Settings opens at **Privacy & Security → Accessibility**,
   turn on **KeyLight**. It starts working within a few seconds, with no restart.

### Option B: build from source

This needs the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/ShivamHimatsingka/KeyLight.git
cd KeyLight
./install.sh
```

Then enable **KeyLight** in Accessibility as above.

> **Note:** Each fresh build gets a new ad-hoc code signature, so macOS asks
> for Accessibility permission again after every rebuild. If KeyLight is
> already in the list, remove it with **−** and turn the new one on.

## Uninstall

```sh
./install.sh --uninstall
```

Then remove KeyLight from **Privacy & Security → Accessibility**.

## How it works

```
 F1 / F2 (top row) ──► display-brightness key event
                          │
                 KeyLight event tap (HID level, system-defined events only)
                          │
            ⌘ held? ──no──► passed through untouched (screen brightness)
                          │ yes
                          ▼
      swallowed and replaced with the keyboard-illumination key
      (one step now, then repeated every 60 ms while the key is held)
```

- KeyLight uses a `CGEventTap` that only subscribes to `NX_SYSDEFINED` events,
  so it is never called for normal typing.
- When it sees the brightness key while ⌘ is down, it swallows the event and
  posts `NX_KEYTYPE_ILLUMINATION_UP` / `NX_KEYTYPE_ILLUMINATION_DOWN` instead.
  macOS then changes the backlight and shows its HUD.
- Hold-to-repeat uses a single `CFRunLoopTimer` that sleeps until a key is
  held and stops on key release. It also stops after 5 s, in case a key-up
  event is ever lost.
- It runs as a launchd LaunchAgent (`local.keylight`) with `KeepAlive`, so it
  starts at login and restarts if it ever exits.

## Requirements and notes

- macOS 11 or later, on Apple silicon or Intel. Tested on macOS 26 with an M5
  MacBook.
- The top row must be in its default media-key mode, where F1/F2 are display
  brightness. Either ⌘ key works. Holding **fn** to send real F1/F2 skips
  KeyLight.
- KeyLight needs **Accessibility** permission to intercept and replace the
  key event. It does no networking and keeps no files apart from its log.
- It reads and creates system-defined events through two undocumented
  `CGEvent` fields (149 and 150, which back `NSEvent`'s `data1`/`data2`). This
  avoids linking AppKit, which more than halves memory use. A future macOS
  version could change these fields.
- Logs go to `/tmp/keylight.log`.

## Troubleshooting

| Problem | Fix |
|---|---|
| Nothing happens | Check that KeyLight is on in Accessibility, and that `/tmp/keylight.log` ends with `KeyLight: active`. |
| Log says "waiting for Accessibility permission" | Turn KeyLight on in Accessibility. If it's already on, remove it with **−** and run `./install.sh` again. |
| Still using Karabiner too | Disable or remove Karabiner's keyboard-brightness rule. If both run, Karabiner handles the key first. |
| Restart it | `launchctl kickstart -k gui/$(id -u)/local.keylight` |

## License

[MIT](LICENSE)
