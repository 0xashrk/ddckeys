# ddckeys

Brightness and volume keys for external monitors on Apple Silicon Macs, over DDC/CI.

- The brightness keys change the brightness of the display under the pointer and show the macOS brightness HUD on that display.
- When the pointer is on the built-in display, the keys work as they always do.
- Option+Shift with a brightness or volume key changes it in quarter steps, as macOS does.
- The volume and mute keys change a monitor's own speakers (or headphone jack) when the Mac plays sound through the monitor, where macOS greys out the volume.
- Presets write several monitor settings at once, from the command line or a global hotkey.
- A command-line tool reads and writes any VCP control.

ddckeys runs as a background agent with no Dock or menu bar icon. It replaces MonitorControl for this job.

## Requirements

- A Mac with Apple Silicon (M1 or later), on macOS 14 or later
- A monitor with DDC/CI turned on in its own menu. Some docks, DisplayLink adapters and Mac HDMI ports do not pass DDC; `ddckeys list` then shows `no DDC` for the display.

## Install

### The easy way: one command

Open Terminal and paste:

```sh
curl -fsSL https://raw.githubusercontent.com/0xashrk/ddckeys/main/scripts/install.sh | bash
```

This downloads the latest release, puts `DDCKeys.app` in Applications, adds the `ddckeys` command, and starts the app. Run the same command again to update.

### Or download it yourself

1. Download `DDCKeys-<version>.zip` from the [latest release](https://github.com/0xashrk/ddckeys/releases/latest) and double-click it to unzip.
2. Drag `DDCKeys.app` into your Applications folder and open it.
3. macOS says it can't check the app for malicious software, because it is not notarised by Apple. Click **Done**, then go to System Settings → Privacy & Security, scroll down and click **Open Anyway** next to DDCKeys.
4. Optional, for the command line:

   ```sh
   ln -sf /Applications/DDCKeys.app/Contents/Helpers/ddckeys /opt/homebrew/bin/ddckeys
   ```

   Use `/usr/local/bin` instead of `/opt/homebrew/bin` if you don't use Homebrew.

### Allow Accessibility

The app needs Accessibility permission to see the brightness and volume keys before macOS does.

1. Open System Settings → Privacy & Security → Accessibility and turn on **DDCKeys**. On first start, macOS also asks for it.
2. The app starts to listen within two seconds. You do not need to restart it.

After an update, macOS treats the new version as a different app. If the keys stop working, remove DDCKeys from that list with the − button and turn the new one on.

On its first start the app adds itself as a login item, so it runs whenever you log in. To stop that, set `"launchAtLogin": false` in the config (see below).

### Build from source

Needs Xcode 16 or later, or its command line tools.

```sh
git clone https://github.com/0xashrk/ddckeys.git
cd ddckeys
scripts/bundle.sh --install
```

This builds `DDCKeys.app` with the `ddckeys` command inside it, copies the app to `/Applications`, links the command into `/opt/homebrew/bin` (or `~/.local/bin` when that is not writable), and starts the app. Without `--install` it only builds `build/DDCKeys.app`; `--zip` also writes the release zip.

The script signs the app with the identity in `DDCKEYS_SIGN_ID`. If that is not set, it uses the first "Apple Development" identity in your keychain, and with none, an ad hoc signature. A stable identity keeps the Accessibility permission across rebuilds; an ad hoc signature changes with every build, so macOS asks again.

### MonitorControl

Quit MonitorControl and remove it from your login items. Both apps act on the brightness keys. ddckeys sees the keys first, so it handles them on external displays, but MonitorControl still acts on the keys that ddckeys passes on for the built-in display.

## Using the keys

| Keys | Pointer on an external display with DDC | Pointer on the built-in display |
|---|---|---|
| Brightness up / down | one step (1/16 by default) | macOS |
| Option+Shift+Brightness | a quarter step | macOS |
| Option+Brightness | macOS opens Displays settings | macOS |

When an external display has no DDC, the keys go to macOS. ddckeys remembers each display's level for 10 seconds after the last key press, so the HUD shows at once. After that, it reads the level from the monitor again, in case you changed it with the monitor's own buttons.

### Volume keys

When the Mac plays sound through a monitor over DisplayPort or HDMI, macOS cannot change the volume: the volume keys show a crossed-out speaker. ddckeys sends those keys to the monitor instead (VCP 0x62), and shows the macOS volume HUD.

| Keys | Sound output is a monitor's speakers | Any other sound output |
|---|---|---|
| Volume up / down | one step (1/16) | macOS |
| Option+Shift+Volume | a quarter step | macOS |
| Mute | sets the volume to 0; press again to return to the previous level | macOS |

- The volume follows the sound, not the pointer. ddckeys finds the monitor whose name matches the sound output (System Settings → Sound → Output).
- Some monitors, such as the Samsung S34C65xV, take volume changes but never report the current level. For those, ddckeys remembers the last level it set, per monitor. The first press on a new monitor starts from 50. If you change the volume with the monitor's own buttons, the next key press jumps back to the level ddckeys remembers.
- Some monitors, the Samsung S34C65xV again, mute themselves when the volume reaches 0 and stay silent at any volume after that. So whenever ddckeys sets a volume above 0, it first tells the monitor to unmute (VCP 0x8D = 2). This also undoes a mute from the monitor's own buttons. If a monitor ever goes silent anyway, `ddckeys set mute 2` brings the sound back.

## Command line

```console
$ ddckeys list
1  AW3423DWF  5FF06E04-8977-4498-9427-D68D62184664  serial 6GND2S3  DDC  under pointer
$ ddckeys get luminance
25 (max 100)
$ ddckeys set luminance 40
$ ddckeys chg brightness -10
30 (max 100)
$ ddckeys --display 1 get contrast
75 (max 100)
$ ddckeys caps
model: AW3423DWF
MCCS: 2.1
0x10 luminance
0x14 colorPreset: 0x01 0x05 0x08 0x0B 0x0C
...
$ ddckeys presets
work: colorPreset=5 luminance=25  display AW3423DWF  hotkey ctrl+opt+cmd+1
$ ddckeys preset work
```

| Command | Does |
|---|---|
| `list` | Lists external displays with their index, name, UUID, serial and DDC support |
| `caps` | Reads the display's capabilities: model, MCCS version, the supported codes and their values |
| `get <control>` | Prints the current value and the maximum |
| `set <control> <value>` | Writes a value, in decimal or `0x` hex |
| `chg <control> <±delta>` | Changes a value by a delta and keeps it within 0 and the maximum |
| `presets` | Lists the presets in the config |
| `preset <name>` | Applies a preset |

A control is a name or a VCP code (`0x10` or `16`). The names are `luminance` (or `brightness`), `contrast`, `colorPreset`, `red`, `green`, `blue`, `input`, `volume`, `mute` (1 mutes, 2 unmutes), `power`, `displayMode` and `firmware`.

`--display <d>` picks the display: an index from `ddckeys list`, or a part of the name or UUID, in any case. Without it, ddckeys uses the external display under the pointer, or else the only external display with DDC.

The command exits with 1 when the display or DDC fails, and with 2 for a bad command, argument or config.

## Config

ddckeys reads `~/.config/ddckeys/config.json`. Every setting is optional, and without the file ddckeys uses the defaults. This example has presets for a Dell AW3423DWF:

```json
{
  "brightnessSteps": 16,
  "fineStepDivisor": 4,
  "launchAtLogin": true,
  "presets": {
    "work": {
      "display": "AW3423DWF",
      "set": { "colorPreset": "0x05", "luminance": 25 },
      "hotkey": "ctrl+opt+cmd+1"
    },
    "evening": {
      "display": "AW3423DWF",
      "set": { "colorPreset": "0x05", "luminance": 5, "contrast": 65 },
      "hotkey": "ctrl+opt+cmd+2"
    },
    "srgb": {
      "set": { "colorPreset": "0x01", "luminance": 40 },
      "hotkey": "ctrl+opt+cmd+3"
    }
  }
}
```

| Setting | Default | Meaning |
|---|---|---|
| `brightnessSteps` | 16 | Key steps from 0 to the maximum, 1 to 100 |
| `fineStepDivisor` | 4 | Option+Shift divides a step by this, 1 to 16 |
| `launchAtLogin` | `true` | Start the app at login. `false` removes the login item. |
| `presets` | none | Presets by name |

A preset has these fields:

- `set` (required): controls and their values. A value is a number, or a string in decimal or `0x` hex. The AW3423DWF's colour presets are `0x01` sRGB, `0x05` 6500K, `0x08` 9300K, `0x0B` User 1 and `0x0C` User 2; see [docs/displays/AW3423DWF.md](docs/displays/AW3423DWF.md).
- `display` (optional): a part of the display's name or UUID. Without it, the preset goes to the display under the pointer, or else to the only external display with DDC. On the command line, `--display` overrides it.
- `hotkey` (optional): modifiers and one key joined by `+`, such as `ctrl+opt+cmd+1`. The modifiers are `ctrl`, `opt`, `shift` and `cmd`. A key is a letter, a digit, `f1` to `f20`, `space`, `return`, `tab`, `escape`, `delete`, `left`, `right`, `up`, `down` or a punctuation key such as `minus` or `/`. A hotkey needs `ctrl`, `opt` or `cmd`, unless its key is an F key.

A preset writes picture modes first (`colorPreset`, `displayMode` and codes from `0xE0`), because a mode change can restore that mode's own brightness. Then it writes the levels, and `input` and `power` last, because the monitor can stop answering after those.

The app checks the file every two seconds and reloads it when it changes. If the file has an error, the app keeps its previous settings and logs the error. To see the error, run `ddckeys presets`.

## Safety

- The command refuses to write the reset codes 0x04 (factory reset), 0x05 (reset brightness and contrast) and 0x08 (reset colour) unless you add `--force`. Presets cannot contain them.
- `input` (0x60) switches the monitor's input. If no computer is on the new input, the screen goes black until you switch back with the monitor's buttons. `power` (0xD6) values 04 and 05 put the monitor into standby or off.
- ddckeys does not check values against the capabilities. Use `ddckeys caps` to see the values that your monitor lists.
- The monitor stores settings in its own memory. When you hold a brightness or volume key, ddckeys writes only the latest level, not every step.

## How it works

- `DDCKit` sends DDC/CI messages over the private `IOAVService` I2C calls on Apple Silicon. It finds each external display's `DCPAVServiceProxy` in the IORegistry.
- The app's event tap sees the brightness and volume keys at the HID level, before event taps at the session level. It swallows a brightness key only when the pointer is on an external display with DDC, and a volume key only when the sound goes to a monitor's speakers that macOS cannot control.
- DDC reads and writes run one at a time on a background queue, so the keys and the HUD respond at once.
- The HUD is the classic macOS brightness or volume HUD, drawn by the system's `OSDUIHelper` process. The private `OSDManager` class used to forward to it, but since macOS 26 it no longer shows the level that it is given. So ddckeys talks to `OSDUIHelper` directly, as MonitorControl 4.4 does. If `OSDUIHelper` cannot be reached, ddckeys draws a look-alike.
- Logs go to the unified log:

  ```sh
  log stream --level debug --predicate 'subsystem == "dev.ashrk.ddckeys"'
  ```

## Monitor settings guide

[docs/displays/AW3423DWF.md](docs/displays/AW3423DWF.md#the-monitors-own-settings-in-plain-terms) explains, in plain terms, every main setting in the Dell Alienware AW3423DWF's own menu: preset modes, Creator mode, Smart HDR, AlienVision, Dark Stabilizer, Response Time, Source Tone Map, Console Mode, AlienFX lighting, the power button LED and OLED care. For each one it says whether ddckeys can change it yet.

Today ddckeys can change brightness, contrast, colour temperature, the red/green/blue gains, headphone volume, input and power. The other settings use Dell codes that are not documented and are not mapped yet.

## Display profiles

[profiles/README.md](profiles/README.md) has an opinionated ICC profile for the AW3423DWF. It uses the primaries from the monitor's EDID, an exact D65 white point, and gamma 2.2 instead of the gamma 1.96 that macOS assumes. `profiles/make_icc.py` builds such a profile for any display from its chromaticities.

## Development

```sh
swift build
swift test
DDCKIT_HW=1 swift test --filter HardwareTests   # needs an AW3423DWF; reads, plus one luminance write of the current value
scripts/bundle.sh
```

| Target | Contents |
|---|---|
| `DDCKit` | DDC/CI framing, VCP get and set, capabilities, display matching |
| `DDCKeysCore` | Config, presets, brightness steps, hotkey parsing, display choice |
| `ddckeys` | The command-line tool |
| `DDCKeysApp` | The background agent: event tap, HUD, hotkeys, login item |

### Releasing

Push a version tag, such as `git tag v0.2.0 && git push origin v0.2.0`. The Release workflow runs the tests, builds `DDCKeys-<version>.zip` with an ad hoc signature, and publishes it as a GitHub release, which the install command picks up.

## Uninstall

1. Set `"launchAtLogin": false` in the config and wait two seconds, or remove DDCKeys in System Settings → General → Login Items.
2. Run:

   ```sh
   pkill -x DDCKeys
   rm -rf /Applications/DDCKeys.app ~/.config/ddckeys
   rm "$(command -v ddckeys)"
   ```

3. Remove DDCKeys from System Settings → Privacy & Security → Accessibility.

## Credits

- [m1ddc](https://github.com/waydabber/m1ddc) showed how to do DDC/CI over `IOAVService` on Apple Silicon and how to match displays to their services.
- [MonitorControl](https://github.com/MonitorControl/MonitorControl) showed how to handle the brightness keys and how to show the system HUD through `OSDUIHelper`.

## License

MIT. See [LICENSE](LICENSE).
