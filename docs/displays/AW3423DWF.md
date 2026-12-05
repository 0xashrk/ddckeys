# Dell Alienware AW3423DWF

34" QD-OLED, 3440 × 1440, up to 165 Hz over DisplayPort. MCCS 2.1. Firmware reports VCP 0xC9 = 0x4106.

## Capabilities string

Read over DDC/CI from a unit made in week 11 of 2024:

```
(prot(monitor)type(LCD)model(AW3423DWF)cmds(01 02 03 07 0C E3 F3)vcp(02 04 05 08 10 12 14(01 05 08 0B 0C) 16 18 1A 52 60(0F 13 11 ) 62 AC AE B2 B6 C6 C8 C9 CA CC(02 0A 03 04 08 09 0D 06 ) D6(01 04 05) DC(00 05 ) DF E0 E1 E2(00 20 21 22 2F 04 1E 1F 0E 12 0B 1B 14 27 23 24 3A ) E3 E5 E8 E9(00 01 02 21 22 24 29 2A 2D 2E ) F0(0A 0D 0E 0F 10 11 13 31 32 34 36 ) EC(01 02 04 06) ED F1 F2 F4(10 11 12 13 14 15 16 17 30 31 32 33 40 41 42 43 45 44 46 ) FD)mswhql(1)asset_eep(40)mccs_ver(2.1))
```

## Standard controls

| Code | Control | Values |
|---|---|---|
| 0x10 | Brightness | 0–100 |
| 0x12 | Contrast | 0–100 |
| 0x14 | Colour preset | 01 sRGB, 05 6500K, 08 9300K, 0B User 1, 0C User 2 |
| 0x16 / 0x18 / 0x1A | Red / green / blue gain | 0–100 |
| 0x60 | Input | 0F DisplayPort, 11 HDMI 1, 13 HDMI 2 |
| 0x62 | Volume of the headphone jack and line-out (no built-in speakers) | 0–100 |
| 0xD6 | Power mode | 01 on, 04 standby, 05 off |
| 0xDC | Display mode | 00, 05 |

Avoid 0x04 (factory reset), 0x05 (reset brightness and contrast) and 0x08 (reset colour).

## Dell-specific controls

0xE0–0xFD are not documented by Dell. Their value lists are in the capabilities string above. They are not mapped yet.

## The monitor's own settings, in plain terms

These are the main settings in the AW3423DWF's on-screen menu (opened with the joystick under the screen). The exact names and options can differ a little between firmware versions.

**Status** says whether ddckeys can change the setting:
- **Works:** ddckeys knows the code and its values.
- **Not mapped:** the setting probably has one of Dell's undocumented codes (0xE0–0xFD), but which code and which values are not known yet. To map one, snapshot every code with ddckeys, change the setting once in the monitor's menu, then snapshot again and compare.

### Picture

| Setting | What it does, simply | Status |
|---|---|---|
| Brightness | How bright the whole screen is. | Works (`luminance`) |
| Contrast | The gap between the darkest and brightest parts. | Works (`contrast`) |
| Colour temperature | How warm (yellowish) or cool (bluish) white looks. 6500K is the standard neutral white. | Works (`colorPreset`: sRGB, 6500K, 9300K, User 1, User 2) |
| Red / green / blue gain | Fine-tunes white by turning each colour up or down. Usually only active in a User colour setting. | Works (`red`, `green`, `blue`) |

### Preset modes

A preset mode is a ready-made bundle of picture settings for one kind of use.

| Mode | What it's for |
|---|---|
| Standard | Everyday use. Full, vivid colour range. Pairs with the ddckeys ICC profile. |
| Creator | Accurate colour for photo, video and design work. You pick a colour space (see below). |
| FPS | First-person shooters: brightens dark areas so enemies in shadows are easier to see. |
| MOBA/RTS | Strategy games: punchier colours and sharper detail. |
| RPG | Role-playing games: richer, more saturated colour. |
| Sports | Sports games and broadcasts: brighter greens and higher contrast. |
| Game 1 / 2 / 3 | Your own saved game setups. |

Status: not mapped.

### Creator mode options

| Setting | What it does, simply | Status |
|---|---|---|
| Colour space | Limits colours to a standard range. **sRGB** is the web and most apps; **DCI-P3** is the wider range Apple screens and films use. | Not mapped |
| Gamma | How quickly the picture goes from dark to bright. 2.2 is the usual choice; 2.4 looks darker and suits a dim room. | Not mapped |

### HDR (Smart HDR)

HDR (high dynamic range) lets bright parts of a picture, like the sun or lamps, get much brighter than the rest, while dark parts stay dark. It only matters for HDR videos and games, and macOS's own HDR switch must also be on.

| Option | What it's for |
|---|---|
| Off | Normal (SDR) picture. Best for everyday work. |
| Desktop | Mild HDR for general use. |
| Movie HDR | Tuned for HDR films. |
| Game HDR | Tuned for HDR games. |
| DisplayHDR True Black | Accurate HDR with highlights up to about 400 nits. The most faithful option. |
| HDR Peak 1000 | Small highlights up to about 1000 nits. Punchier, but large bright areas can look dimmer. |

Status: not mapped.

### AlienVision

Game overlays on part of the screen, meant for competitive play.

| Option | What it does, simply |
|---|---|
| Night Vision | Brightens dark areas inside a window, like night-vision goggles. |
| Clarity | Sharpens edges inside the window. |
| Chroma | Exaggerates colour so movement stands out. |
| Crosshair | Draws a fixed aiming dot or cross in the centre of the screen. |
| Window size | How big the AlienVision area is. |

Status: not mapped.

### Gaming and motion

| Setting | What it does, simply | Status |
|---|---|---|
| Dark Stabilizer | Lifts the darkest shades so detail in shadows is easier to see. Makes blacks look greyer. | Not mapped |
| Response Time | How fast pixels change colour. Faster means less blur in motion; OLED is already very fast. | Not mapped |
| Source Tone Map | For HDR: lets the game or video decide how bright highlights get, instead of the monitor. | Not mapped |
| Console Mode | Settings for a PlayStation or Xbox over HDMI, such as HDR tuning for consoles. | Not mapped |

### Lights and power

| Setting | What it does, simply | Status |
|---|---|---|
| AlienFX lighting | The coloured lights on the back of the monitor and the alien head logo: colour and effect. | Not mapped |
| Power Button LED | Whether the power button glows when the monitor is on. | Not mapped |
| Input | Which cable the monitor shows: DisplayPort, HDMI 1 or HDMI 2. | Works (`input`), but switching away from your Mac blanks the screen |
| Power | On, standby or off. | Works (`power`), but standby or off blanks the screen |

### OLED care

| Setting | What it does, simply |
|---|---|
| Pixel Refresh | A short routine that evens out pixel wear to prevent burn-in. The monitor runs it on its own when it goes to sleep, so leave it plugged in. |
| Panel Refresh | A longer, deeper version that runs about once a year or when the monitor asks. Don't interrupt it. |

These are maintenance routines, not settings to change from a Mac.
