# CoolStat

[简体中文](README.zh-CN.md) · [Build locally](#build-locally) · [License](LICENSE)

CoolStat fits six live readings into one macOS menu bar item. The compact layout measures about **106 pt** across. Each column has a fixed width, so a jump in network traffic won't push the other numbers sideways.

```text
2450    18%    42K
 56°    62%   3.1M
```

| Example | Left | Middle | Right |
| --- | --- | --- | --- |
| Top row | Fan speed in RPM | CPU usage | Upload per second |
| Bottom row | Highest CPU temperature | Memory usage | Download per second |

The numbers above are illustrative. Hover for labels and units, or click for the full panel. VoiceOver announces the readings with their names.

- **Memory** shows the percentage in use. The color of that number tracks macOS memory pressure. Amber indicates a warning and red indicates critical pressure.
- **Fan speed** shows the mean on a dual-fan Mac. A zero is a valid reading. A dash means the reading is unavailable.
- **Network speed** uses bytes per second. After an interface change or wake, CoolStat needs a fresh pair of samples before it can show a rate.

## Build locally

Use macOS, Xcode with Swift 6, and an Apple Development or Developer ID Application signing identity in Keychain. From the repository root, choose an unused output path.

```sh
out="$PWD/dist/CoolStat.app"
FANBAR_APP_OUTPUT="$out" zsh scripts/package-local.sh &&
  zsh scripts/verify-local-monitor.sh "$out"
```

The verifier checks signatures, service identity and resources without starting the app. Check the minimum macOS version it reports for your build. The local build omits the widget and upstream automatic updates.

## First launch

1. If another app controls your fans, return control to macOS and quit that app first. Check its login item so it won't restart alongside CoolStat.
2. Copy the verified app to Applications and launch it there. Check the menu bar layout and login setting. Earlier builds with a different app identifier have separate preferences.
3. Leave fan control on Automatic for monitoring. Manual targets and temperature curves require compatible hardware and a privileged helper, a background service that macOS must authorize. The app and helper must share a signing team.

To query the running app without starting it, use the bundled command-line tool. Its executable retains the upstream name.

```sh
"/Applications/CoolStat.app/Contents/Helpers/fanbar" status --no-launch
```

A successful command alone does not confirm a physical change in fan speed. Compare the target with the measured RPM.

## Development and credits

This repository contains the macOS app, helper, command-line tool and tests. Use `scripts/package-local.sh` for local builds. The upstream release workflow, web service and distribution assets are outside this source snapshot. Run `swift test` to check the app and helper against simulated hardware.

CoolStat is derived from [helson-lin/FanBar](https://github.com/helson-lin/FanBar) under [GPL-3.0](LICENSE). It uses its own name and icon. The sensor catalog and network counter reader draw on [exelban/stats](https://github.com/exelban/stats) (MIT). See [third-party notices](THIRD_PARTY_NOTICES.md) and the [Sparkle license](ThirdParty/Sparkle-LICENSE.txt).

<!-- CONTRIBUTORS:START -->
<!-- CONTRIBUTORS:END -->
