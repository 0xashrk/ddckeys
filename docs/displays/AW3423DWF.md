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
