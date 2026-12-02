# KeyLight

A tiny macOS background agent that turns **⌘F1 / ⌘F2** into keyboard-backlight
**down / up**. It's a lightweight replacement for a Karabiner-Elements rule.

- One ~2.5 MB process (plain C, CoreGraphics only). No driver, no virtual keyboard, no menu-bar icon.
- It listens only for media/brightness key events, so normal typing never wakes it.
- It sends the native illumination keys, so you get macOS's own HUD and step size.
  Hold the key to keep stepping, like the volume keys.

## Install

```sh
./install.sh
```

This builds `~/Applications/KeyLight.app` and registers a LaunchAgent
(`local.keylight`) that starts it at login and keeps it running. On first run,
enable **KeyLight** in *System Settings → Privacy & Security → Accessibility*.
It starts working within a few seconds, with no restart needed.

Rebuilding changes the app's ad-hoc signature, so macOS will ask for
Accessibility permission again after each `./install.sh`.

## Uninstall

```sh
./install.sh --uninstall
```

## Notes

- It works with the top row in its default media-key mode, where F1/F2 are
  display brightness. Either Command key triggers it.
- It uses a CGEventTap. It reads and creates system-defined events through two undocumented CGEvent fields (149 and 150, which back NSEvent data1/data2), so it does not need AppKit.
- Logs go to `/tmp/keylight.log`.
