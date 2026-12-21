# BrightSync

<img src="Packaging/AppIcon.png" alt="BrightSync icon" width="120" align="right">

Mirror the built-in display brightness of an Apple Silicon Mac to external
displays over DDC/CI.

Change the brightness with the keyboard or Control Center, or let the ambient
light sensor change it. Every connected external display with DDC support
follows immediately. BrightSync is a small menu bar app. It follows the
built-in brightness through the same notification that the system UI uses,
and sends the mapped luminance straight to the display over I2C. The settings
are behind the sun icon in the menu bar, and you can hide that icon. Changes
apply immediately.

BrightSync also works in clamshell mode. When the lid is closed, BrightSync
handles the brightness keys itself and shows a brightness overlay. The keys
work the same as they do on the built-in display. See
[Clamshell mode](#clamshell-mode).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/images/how-it-works-dark.svg">
    <img src="Resources/images/how-it-works-light.svg" width="830" alt="Animation of a laptop and an external display at the same brightness. A brightness key on the laptop changes both. The ambient light sensor also changes both.">
  </picture>
</p>

## Install

```sh
brew install --cask pszypowicz/tap/bright-sync
```

You can also download the `.dmg` from the
[latest release](https://github.com/pszypowicz/BrightSync/releases/latest)
and drag BrightSync into Applications.

After you install, turn on launch at login with the toggle in Settings. The
toggle in System Settings > General > Login Items & Extensions controls the
same state. When macOS asks for Accessibility access, grant it. The clamshell
brightness keys need it.

To build from source, you need Xcode 27.3 or newer with Swift 6.4. To build
and install, run:

```sh
scripts/install-app.sh
```

The script signs the app with a "Developer ID Application" identity from your
keychain. To use a different certificate, pass `--sign <substring>`. For an ad
hoc signed build, pass `--sign adhoc`.

The app executable is also the `brightsync` command. A Homebrew install puts
it on your PATH, and `brew uninstall` removes it. If you installed from the
DMG, open Settings (menu bar icon > Settings…) and click
**Command-Line Tool > Install**. This makes a symlink to `brightsync` in
`/opt/homebrew/bin` or `~/.local/bin`, so it does not need `sudo`. The same
button removes the symlink.

BrightSync writes to the unified log. To watch it, run:

```sh
log stream --predicate 'subsystem == "cz.szypowi.brightsync"'
```

To see the output in a terminal instead, quit the menu bar app and run
`brightsync --verbose`. That command starts its own copy of the app, and two
copies write to the same displays.

## Usage

```
brightsync                     run the menu bar app in the foreground
brightsync --list              show displays and current values, then exit
brightsync --once              sync once and exit
brightsync --set-external 40   write luminance percent (0-100) to all
                               external displays and exit; the next
                               brightness change re-syncs over it
brightsync --help              all flags
```

If you open the app while it is already running, it shows the Settings window.
When the menu bar icon is hidden, use this to get to Settings.

## Configuration

The Settings window (menu bar icon > Settings…) controls launch at login, the
menu bar icon, the clamshell brightness keys, and the brightness mapping
curve. macOS manages launch at login, so only Settings and System Settings
can change it. The other values live in the `cz.szypowi.brightsync` defaults
domain. You can change them with `defaults` from a script, and the changes
apply immediately without a restart. For example:

```sh
defaults write cz.szypowi.brightsync min -float 10
defaults write cz.szypowi.brightsync gamma -float 1.4
```

To see the values, run `defaults read cz.szypowi.brightsync`. To reset a key,
run `defaults delete cz.szypowi.brightsync <key>`. These are the keys:

- `min` and `max` (`-float`) set the external luminance range (0-100) that
  the internal brightness 0..1 maps to. If the external display gets too dark
  at the low end, raise `min`.
- `gamma` (`-float`) is the curve exponent that BrightSync applies to the
  internal brightness before the mapping. Values above 1 keep the external
  display dimmer in the midrange. Values below 1 keep it brighter.
- `intervalMs` (`-int`) is the wait in milliseconds after each write of a
  brightness change. Brightness changes arrive in bursts because macOS ramps
  the brightness smoothly. BrightSync sends only the most recent value at
  this rate. If your display is unreliable under rapid DDC traffic, raise
  this value. The default is 50. If the value is below 10, BrightSync does
  not start. Settings has no control for this key, so use `defaults` to
  change it.
- `clamshellKeys` (`-bool`) makes BrightSync handle the brightness keys while
  the lid is closed. The default is `true`. See
  [Clamshell mode](#clamshell-mode).
- `showMenuBarIcon` (`-bool`) shows the sun icon in the menu bar. The default
  is `true`.

## Clamshell mode

When the lid is closed, the built-in panel goes offline and macOS ignores the
brightness keys. BrightSync handles the keys itself with an event tap (a hook
that receives keyboard events). Each key press steps a virtual brightness
through the same mapping curve, and BrightSync writes the result to the
external displays. Option+Shift+key gives fine quarter steps, the same as on
the built-in display.

A short overlay shows a sun icon and the luminance percentage. The icon shows
whether the brightness went up or down, and the overlay uses Liquid Glass.
When you open the lid, macOS controls the keys again.

- Clamshell mode needs the Accessibility permission (System Settings >
  Privacy & Security > Accessibility). BrightSync asks for it on first start
  and uses the grant as soon as you give it. All other features work without
  it.
- If you build from source, sign with a stable identity, such as the default
  Developer ID or a self-signed code-signing certificate. macOS ties the
  Accessibility grant to the signature, so you must approve each ad-hoc build
  again.
- Some displays have native macOS control, such as the Apple Studio Display
  and Pro Display XDR. If one of them is online, BrightSync passes the key
  presses through to macOS, also in clamshell mode.
- The starting value is the last brightness before the lid closed. If
  BrightSync starts with the lid already closed, it uses the luminance that
  the display reports.

## Requirements and limitations

- An Apple Silicon Mac with macOS 27 or newer. BrightSync sends DDC through
  the Apple DCP I2C service. Intel Macs need a different mechanism, such as
  [ddcctl](https://github.com/kfix/ddcctl).
- The display must have DDC/CI enabled. This is usually a setting in the
  on-screen menu of the display, and most displays have it on by default.
- Direct HDMI, DisplayPort, and USB-C connections work. DisplayLink docks do
  not pass DDC, and some hubs and KVM switches are unreliable.
- macOS controls Apple displays (Studio Display, Pro Display XDR) natively,
  and BrightSync ignores them.
- All external displays receive the same mapped value.
- BrightSync uses private macOS APIs (DisplayServices brightness
  notifications and IOAVService I2C). The popular brightness utilities use
  the same APIs.

## How it works

1. `DisplayServicesRegisterForBrightnessChangeNotifications` delivers a
   callback with the new built-in brightness each time it changes, from any
   source. The function is in the private DisplayServices.framework, and
   BrightSync resolves it at runtime.
2. BrightSync maps the value through `min + (max - min) * value^gamma` and
   scales it to the luminance range that the display reports.
3. `IOAVServiceWriteI2C` (IOKit) writes the DDC/CI luminance VCP (0x10) to
   every `DCPAVServiceProxy` IORegistry entry located `External`.
4. Display hotplug, sleep and wake, and clamshell transitions start a
   debounced re-discovery and re-sync. IOKit notifications drive this.
   General-interest messages from `IOPMrootDomain` report the lid state
   (through `AppleClamshellState`) and wake from sleep. First-match and
   terminate events for `DCPAVServiceProxy` report display attach and
   detach.
5. Displays that wake from sleep or reconnect can drop the first write. For
   this reason, BrightSync opens a settle window (a short period of read-back
   checks). It opens one at startup, after a settings change, and after each
   re-discovery. It also opens one after a display starts to reject writes.
   In this window, BrightSync makes up to ten checks about one second apart.
   Each check reads the luminance back. If the display did not keep the
   value, BrightSync writes it again. A display that does not answer reads
   gets the value again at each check.
6. In clamshell mode (no built-in display online), an active CGEvent tap
   captures the brightness key events. BrightSync steps a virtual brightness
   through the same mapping and draws a short overlay with the step
   direction and percentage.

## Acknowledgments

The DDC/CI-over-DCP technique comes from the
[m1ddc](https://github.com/waydabber/m1ddc) tool. The DisplayServices
notification approach comes from the
[MonitorControl](https://github.com/MonitorControl/MonitorControl) and
[Lunar](https://github.com/alin23/Lunar) apps. The IOKit lid and hotplug
notification approach also comes from Lunar. If you want a GUI and
per-display control, use those excellent apps instead.

## License

MIT
