# Making the AW3423DWF follow True Tone: research and measurements

5 December 2026, 01:10–02:30 UTC. MacBook Pro 16" (Mac16,5, M4 Max), macOS 27.2.1 (26B131), on battery. Dell AW3423DWF on DisplayPort; macOS calls it display 4 and the built-in display 1. True Tone on. Night Shift came on at 01:27; this research did not turn it on. The room was dim: the light sensor read 4–18 lux.

Labels used below:
- **[measured]**: run on this Mac or this monitor during this research.
- **[inferred]**: reasoned from measurements, framework strings, logs, manuals or forums, but not seen directly.

## Summary

- **macOS already tells us True Tone's white point.** A private call in Apple's CoreBrightness framework returns the white point and colour matrix that True Tone applies to each display. The call is `BrightnessSystemClient`, property `ColorRamp`. It needs no special permission, and one read takes about 0.05 ms. [measured]
- **macOS probably already applies True Tone to the Dell.** CoreBrightness runs a separate True Tone module for the Dell. It gives the Dell a white that matches the MacBook's to within Δu′v′ 0.001, which is too small to see. It applies this white as a colour matrix inside the Mac's display pipeline, not inside the monitor. If that matrix reaches the screen, adding DDC gains on top would apply True Tone **twice**: a 5130 K white would become about 4200 K. Apple's support page only promises this for displays up to 32", and the Dell is 34", so it must be checked by eye. The check takes one minute (section 5). [inferred from measured state and logs]
- **If the Dell does not follow True Tone, the feature is cheap to build.** Reading the white point every 30 seconds costs under 0.001% CPU, about 4 wake-ups a minute and about 12 µW. That is about a tenth of a second of battery per full charge. Even reading every second costs only 0.017% CPU and about 3 seconds of battery per charge. One DDC write takes 3.4 ms, of which 0.07 ms is CPU time. [measured]
- **The monitor changes colour mode by itself.** Writing any red, green or blue gain moves the AW3423DWF to its User 2 colour mode (0x14 = 0x0C), even from 6500K or User 1. The gains then stay as written. Setting 0x14 back to 5 returns to the 6500K white. Gain writes sent about 70 ms and 135 ms after that automatic switch were lost. The monitor did not disconnect or change video mode during 77 test writes. Software cannot tell whether the monitor shows its on-screen banner. [measured]
- **Recommendation: do the one-minute eye check before building anything.** If the Dell already follows True Tone, do not build this. If it does not, build it as described in section 5:
  - read the Dell's own `ColorRamp` every 30 s, and act only after True Tone's 20-second ramp has finished
  - move each gain by at most 2 steps every 5 s, in User 2 mode
  - go back to 6500K when the lid closes, the displays sleep, HDR turns on, True Tone turns off, or the feature is off in config

Expected cost if built: under 15 µW in total, which is under a second of battery per day. DDC traffic is about 30–100 writes an hour while the room light changes and almost none when it is steady.

## 1. Reading True Tone's white point

### What works: `BrightnessSystemClient` and `ColorRamp` [measured]

CoreBrightness (`/System/Library/PrivateFrameworks/CoreBrightness.framework`) talks to the `corebrightnessd` daemon over XPC. Its `BrightnessSystemClient` class reads properties by name. An ad-hoc compiled, unsigned command-line probe read 147 properties this way. No entitlement or prompt was needed.

```objc
dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW);
BrightnessSystemClient *c = [[NSClassFromString(@"BrightnessSystemClient") alloc] init];
NSDictionary *ramp = [c copyPropertyForKey:@"ColorRamp" andDisplay:4]; // CGDirectDisplayID; plain copyPropertyForKey: gives the built-in
```

This is what came back for the Dell at 01:24 UTC, with True Tone on and Night Shift off:

```
ColorRampPeriod = 0;
ColorRampTarget = (0.8983826, 0.08722837, 0.01438901, -0.004152777, 0.8248017, 0.00184158, -0.007623455, -0.02710244, 0.6878182);
ColorRampTimestamp = "2026-12-04 23:47:04 +0000";
ColorRampWhitePointTarget = (0.3417983, 0.3509474);
ColorScaler = 1;
```

| Field | Meaning |
|---|---|
| `ColorRampWhitePointTarget` | CIE 1931 x, y of the white True Tone is giving that display. |
| `ColorRampTarget` | A 3 × 3 matrix, row by row, that macOS applies to that display's pixels. On the Dell its rows add up to 1.000, 0.823 and 0.653, so it scales green and blue down. [inferred] It works on the panel's linear RGB: through the Dell's EDID primaries this gives white at (0.3488, 0.3511), Δu′v′ 0.005 from the x, y target, so it carries a small extra tint. CoreBrightness also reports `LabShift` a = −4.5, b = +2.1. |
| `ColorRampTimestamp` | When the matrix last changed. |
| `ColorRampPeriod` | Always 0 here: during a ramp, each frame is published as its own value (see Notifications). |

Other properties that a follower needs:

| Property | Value seen | Use |
|---|---|---|
| `ColorAdaptationEnabled` | 1 | The True Tone switch. |
| `ColorAdaptationActive` | 1, also per display | True Tone is running for that display. |
| `SupportedColorFX` (display 4) | `SupportsAmbientColorAdaptation = 1; SupportsNightMode = 1` | CoreBrightness supports True Tone and Night Shift on the Dell. |
| `CBAggregatedConfig` | `BlueLightReductionFactor` 0 or 1, `ColorAdaptationActive` 1 | Says whether Night Shift is mixed in. |
| `ColorAdaptationStrength`, `ColorAdaptationMode` | 0.2, 1 | True Tone's strength setting. |
| `CBDisplayList` | `(1, 4)`; `(1)` while the displays slept | Displays CoreBrightness is driving. |
| `CBClamshellState` | 0 | Lid state. |
| `AggregatedLux` | 4–18 lux; 0.43 while the displays slept | Room light. |

White points seen [measured]:

| Time (UTC) | State | Built-in (display 1) | Dell (display 4) | About |
|---|---|---|---|---|
| 01:24 | True Tone | (0.3414, 0.3523) | (0.3418, 0.3509) | 5130 K |
| 01:35 | True Tone + Night Shift | (0.4052, 0.3966) | (0.4060, 0.3953) | 3530–3570 K |
| 01:29 | Room light measured by the sensor (True Tone's "Harmony" target, from the log) | (0.4089, 0.3969) | (0.4088, 0.3962) | 3480 K |

Each row's two displays differ by Δu′v′ 0.001. The white is the same; each panel gets its own matrix.

Someone switched True Tone off at 01:28:49 and on again at 01:29:03; this research did not do it. corebrightnessd logged `ColorAdaptationEnabled` = 0 and then 1. Both displays ramped to native white over 2 s: the built-in from (0.4089, 0.3969) to (0.3127, 0.3290), and the Dell from (0.4088, 0.3962) to (0.3125, 0.328125). They then ramped back. Afterwards `ColorRampTimestamp` read 01:29:05.

**Night Shift is folded into the same value.** When Night Shift came on at 01:27, `BlueLightReductionFactor` went from 0 to 1. The Dell's target then moved from (0.3418, 0.3509) to (0.4060, 0.3953). No property gives a white for True Tone alone. `CBAggregatedConfig.BlueLightReductionFactor` says whether Night Shift is in it.

**Speed.** I timed 20,000 back-to-back reads. Each took 45–50 µs of wall time and 22 µs of client CPU. corebrightnessd's CPU time grew by 0.57 s and 0.50 s over two such bursts. That is 25–28 µs of daemon CPU per read.

### What does not work [measured]

| Tried | Result |
|---|---|
| `CoreDisplay_GetCurrentWhitePoint(&x, &y)` | Writes nothing; `CoreDisplay_GetWhitePointMode` = 3 and `CoreDisplay_IsCustomWhitePointSet` = 0. This is the custom white-point API for presets, not True Tone. |
| `SLSCopyDisplayInfoDictionary` (SkyLight) | Only fixed EDID values: built-in 0.3127/0.329, Dell 0.3125/0.328125. |
| `IOMobileFramebufferGetMatrix` on each framebuffer | Opens without entitlements. Types 0–5 return kIOReturnUnsupported (0xE00002C2), and types 6–7 return zeros. |
| IORegistry (`ioreg -l -r -c IOMobileFramebufferShim`) | Only fixed flags, such as `IOMFBWPASupported` = 1 on all five framebuffers including the external ones, `AmbientBrightness` and `GCPStrength`. No live white point. |
| Light sensor (`AppleSPUVD6286`, VD6286 colour sensor) | `CurrentLux` in ioreg. SaintD1smas/TrueTone reads its HID event (type 12) for lux and CCT. That is the room's light, not True Tone's output. |
| Gamma tables (`CGGetDisplayTransferByTable`) | Identity on both displays, so True Tone does not use gamma tables. |
| Darwin notifications (`notifyutil -w` on `com.apple.CoreBrightness.Client.TrueTone`, `…Client.Adaptation`, `com.apple.corebrightness.extdisplay.harmony.state`, `…extdisplay.als.colorsample`) | No posts in 20 minutes, even though the Dell reconnected and its True Tone ramp ran. |
| `CBTrueToneClient`, `CBAdaptationClient`, `CBBlueLightClient` (methods listed through the objc runtime) | Give on/off, mode, strengths and the Night Shift CCT. None gives the white point. System Settings' `TrueToneModule` uses `CBTrueToneClient`. |

### Notifications or polling [measured]

You can subscribe instead of polling:

```objc
[c registerDisplayNotificationCallbackBlock:^(NSString *key, uint64_t displayID, id value) { … }];
[c registerNotificationForKeys:@[@"ColorRamp"] andDisplay:4];
```

The block's argument order matters. A block declared as (key, value, display) crashed in `objc_retain`.

- **When nothing changes, nothing arrives.** There were no `ColorRamp` notifications during 20 minutes of steady True Tone.
- **During a ramp, every frame arrives.** The Dell reconnected at 01:53:41, during another agent's EDID test. Display 4 then sent 113 `ColorRamp` notifications in 1.97 s, from native white to the target. That is 57 a second, with a median gap of 17 ms.
- **What this means.** True Tone's own ramps last 20 s (227 of 275 in the log), 60 s (28), 2 s (14) or 5 s (4). A plain subscription costs nothing in steady light but may wake the app about 1,100 times per 20-second ramp. [inferred: this assumes the built-in's ramps are published frame by frame like the reconnect ramp] Either use the first notification only as a trigger (unsubscribe, read once the ramp is over, subscribe again), or poll every 30 s. Polling is simpler and costs almost nothing (section 3).

### How often True Tone changes [measured]

corebrightnessd logs each new True Tone target as a `[WP update: Harmony]` line. The log store kept 33 hours of them (3–5 Dec). Each change appears once for the built-in and once for the Dell; these pairs were merged.

- 275 changes: 8.3 per hour on average, but bursty. Most hours had 0–8 changes; one afternoon hour of changing daylight had 132.
- Median gap between changes: 11 s inside a burst. Longest quiet spell: 9.1 hours.
- Size of a change: median Δu′v′ 0.0038, about one just-noticeable difference. 90th percentile 0.042; largest 0.060 (True Tone switched off and on).
- In light below 10 lux True Tone stops following and keeps its last white. corebrightnessd logged "current lux (9.000000) below minumum harmony threshold (10.000000)".

### Stability across macOS versions [inferred]

This is a private API. `BrightnessSystemClient` and the `CB…Client` classes go back to the Night Shift and True Tone releases (macOS 10.12.4–10.13), and System Settings uses them itself. However, `ColorRamp` and its dictionary keys are undocumented and could change in any release; only macOS 27.2.1 was checked here.

To keep the risk small:
- look up the class and selectors at run time
- check every value's type
- do nothing (leave the monitor at 6500K) if anything is missing

SaintD1smas/TrueTone warns "Do not dlopen CoreBrightness in-process — it destabilises the ObjC runtime". We did not see that. A watcher with CoreBrightness loaded ran for 30 minutes and used 0.07 s of CPU, and about 20 short probes ran cleanly. The one crash was our own wrong block signature. [measured]

### How other apps do it

| App | Follows True Tone's colour? | How |
|---|---|---|
| [Lunar](https://www.reddit.com/r/macapps/comments/107lduv/can_lunarfyi_replicate_true_tone_and_night_shift/) | No | The developer says it is not needed: "True Tone and Night Shift are already applied by default to external monitors." Lunar syncs brightness only. |
| [MonitorControl](https://github.com/MonitorControl/MonitorControl/discussions/911) | No | Requested in 2022, not built. |
| [BetterDisplay](https://github.com/waydabber/BetterDisplay/discussions/3368) | Not True Tone itself | The maintainer says "True tone should affect external screens by default (unless they are registered as a television or not natively connected)". It has a separate colour-temperature sync. |
| [SaintD1smas/TrueTone](https://github.com/SaintD1smas/TrueTone) (MIT) | Builds its own | Reads the sensor's lux and CCT without entitlements and computes its own adaptation in the external panel's EDID primaries. It applies the result with gamma tables and uses DDC (m1ddc) only for brightness. It says the built-in's True Tone "is invisible to us — Apple applies it in DCP"; it did not find `ColorRamp`. |

Apple's [support page](https://support.apple.com/en-gb/102147) says: "True Tone can also adjust external displays up to 32 inches, excluding TVs and projectors, when connected to a Mac laptop computer with its lid open." The Dell is 34.3" (801.6 × 338.7 mm from `CGDisplayScreenSize`).

### Does macOS already apply True Tone to the Dell? [inferred from measured state]

Signs that it does:
- corebrightnessd has a colour module for display 4. Its log says `supported = 1`, `harmony available: 1 (clamshell: 0 | color ALS available | overriden: 0)` and `Calling SKL with initial whitepoint ( 0.312500 | 0.328125 )`, which is the Dell's EDID white handed to SkyLight, the window server's framework.
- Display 4 has its own `ColorRamp`, built for the Dell's primaries, with `ColorAdaptationActive` = 1 and `SupportsAmbientColorAdaptation` = 1.
- When the Dell reconnected, its matrix ramped frame by frame for 2 s, which is what a smooth on-screen change needs.
- The external framebuffers report `IOMFBWPASupported` = 1.
- The Lunar and BetterDisplay developers both say True Tone already reaches natively connected external monitors. Users on [Ask Different](https://apple.stackexchange.com/questions/387533/external-display-color-changes-when-macbook-lid-is-closed) report the same.

Signs against: Apple's 32" limit, and QuartzCore contains the message "white point control not supported on this display". That message did not appear in 30 hours of WindowServer logs (info and debug included). Software cannot read the final pixels after the display pipeline, because screenshots are taken before it, so only an eye check can settle this.

## 2. From a white point to monitor gains

### The maths [computed]

The Dell's EDID gives these chromaticities: red (0.7070, 0.2842), green (0.2451, 0.7158), blue (0.1465, 0.0527), white (0.3125, 0.3281). The same values are in `profiles/README.md` and in the framebuffer's `ColorElements`.

1. Build the RGB→XYZ matrix M from the primaries, scaled so that RGB (1, 1, 1) gives the native white.
2. For a target (x, y), take XYZ = (x/y, 1, (1 − x − y)/y) and solve g = M⁻¹ · XYZ.
3. Divide g by its largest value, so one channel stays at 100.
4. If the monitor's gain scales light linearly, the DDC value is 100 · g. If it scales the gamma-encoded signal (gamma 2.2), the DDC value is 100 · g^(1/2.2).

Which of the two the AW3423DWF does is unknown without a colorimeter. The "linear" column is the safer first guess; a strength trim in config can correct it by eye.

| Target | x, y | CCT | Δu′v′ from native | Linear gains | DDC if linear | DDC if encoded | Peak white |
|---|---|---|---|---|---|---|---|
| Native (EDID) | 0.3125, 0.3281 | 6523 K | 0 | 1 / 1 / 1 | 100/100/100 | 100/100/100 | 100% |
| D65 | 0.3127, 0.3290 | 6505 K | 0.0005 | 0.997 / 1.000 / 0.993 | 100/100/99 | 100/100/100 | 100% |
| Planckian 6000 K | 0.3220, 0.3318 | 6004 K | 0.0062 | 1.000 / 0.932 / 0.897 | 100/93/90 | 100/97/95 | 94% |
| True Tone at 01:24 | 0.3418, 0.3509 | 5128 K | 0.0197 | 1.000 / 0.871 / 0.700 | 100/87/70 | 100/94/85 | 89% |
| Planckian 5000 K | 0.3450, 0.3516 | 5007 K | 0.0215 | 1.000 / 0.851 / 0.677 | 100/85/68 | 100/93/84 | 87% |
| Planckian 4000 K | 0.3805, 0.3767 | 4006 K | 0.0433 | 1.000 / 0.740 / 0.440 | 100/74/44 | 100/87/69 | 77% |
| True Tone + Night Shift at 01:35 | 0.4060, 0.3953 | 3531 K | 0.0581 | 1.000 / 0.682 / 0.314 | 100/68/31 | 100/84/59 | 72% |

Another option is to copy macOS's own matrix: its rows on the Dell add up to 1.000 / 0.823 / 0.653. That gives white at (0.3488, 0.3511), about 4860 K, which is Δu′v′ 0.005 from the x, y target.

**Step size.** At the 5000 K setting, one DDC step on one channel moves white by Δu′v′ 0.0008–0.0011 (linear law) or 0.0017–0.0022 (encoded law). That is below the roughly 0.004 needed to notice a difference.

**Gains are not a full colour adaptation.** Gains give the same white as macOS's matrix, but saturated colours come out a little differently. Gains can only scale each channel, while the matrix mixes channels. The difference is Δu′v′ 0.016 for pure green, 0.011 for blue, 0.018 for magenta and 0.004–0.005 for skin and sky tones. That is fine for comfort but not for colour work.

**If both act at once.** With macOS's matrix and DDC gains applied together, the True Tone white at 01:24 (5128 K) becomes 4198 K and peak white drops to 79%. With Night Shift, 3531 K becomes 2370 K and peak white drops to 55%. This is why the eye check comes first.

### What the AW3423DWF does with gain writes [measured on the monitor, approved by Ash]

The test program was guarded so that it could write only these codes:
- 0x14 = 5, 0x0B or 0x0C
- 0x16, 0x18 and 0x1A within 0–100
- 0x10 back to its original value

It snapshotted 34 VCP codes before and after each step. It also logged display reconfiguration callbacks and the light sensor.

At the start: 0x14 = 5 (6500K), gains 100/100/100, luminance 0, contrast 75, Dell register 0xE2 = 0x00.

| Step | Written | Read back: preset, R, G, B | 0xE2 |
|---|---|---|---|
| In 6500K | 0x1A = 40 | 0x0C, 100, 100, 40 | 0x14 |
| | 0x1A = 100 | 0x0C, 100, 100, 100 | 0x14 |
| | 0x14 = 5 | 5, 100, 100, 100 | 0x00 |
| Select User 1 | 0x14 = 0x0B | 0x0B, 100, 100, 100 | 0x0E |
| In User 1, three writes 65 ms apart | 0x16 = 100, 0x18 = 87, 0x1A = 70 | 0x0C, 100, 100, 100 (green and blue lost) | 0x14 |
| | 0x1A = 40 | 0x0C, 100, 100, 40 | |
| Blue ramp 41 → 100, one step every 150 ms | 60 writes | 0x0C, 100, 100, 100; all 60 OK, 2.5–3.7 ms each | |
| Select User 2 | 0x14 = 0x0C | 0x0C, 100, 100, 100 | 0x14 |
| | 0x1A = 70, then 100 | 0x0C, 100, 100, 70, then 100 | |
| Back to 6500K, then gains 100/100/100 | 0x14 = 5, then 0x16, 0x18, 0x1A | 0x0C again: the gain writes moved it back to User 2 | 0x14 |
| Final restore | `ddckeys set colorPreset 5` | 5, 100, 100, 100; luminance 0, contrast 75 | 0x00 |

What this shows:
1. **The monitor accepts a gain write in any mode, but every gain write moves it to User 2 (0x14 = 0x0C).** This includes writing 100 right after selecting 6500K. 0xE2 is Dell's preset-mode register. Its value 0x14 in User 2 is probably the OSD's "Custom Color" mode. [inferred]
2. **User 1 cannot hold DDC gains.** The first gain write moved the monitor to User 2.
3. **In User 2, gains stay as written.** A 60-step ramp had 60 of 60 writes accepted.
4. **Writes right after an automatic mode switch are lost.** The two writes about 70 ms and 135 ms after the switch did not take effect. A gain write about 5 s later did. The exact safe gap between those two points was not measured: a second timing test was planned, but the monitor was off the bus (displays asleep) when this report was written.
5. **0x14 = 5 restores 6500K** and 0xE2 = 0x00. Gains then read 100/100/100.
6. **No disconnects.** There were no display reconfiguration callbacks and no hot-plug events during 73 s of writes, which included 5 mode changes and 77 writes.
7. **The light sensor saw no difference.** It faces the user, so it cannot see the monitor. Whether the monitor shows an on-screen banner, or visibly jumps when the mode changes, cannot be seen from software. This is an open question for the eye check.
8. **Register 0x52 (MCCS "active control") is harmless.** It changes to the last code written (0x1A or 0x18).
9. **Restored.** The monitor was put back to 0x14 = 5, gains 100/100/100, luminance 0, contrast 75 and 0xE2 = 0x00, and this was checked with `ddckeys get`.

The Dell [user guide](https://gzhls.at/blob/ldb/c/0/e/8/e3e9e8141c4e3c79300e81f56075ee8674c7.pdf) (pages 41–42 and 53) agrees:
- Custom Color lets you "adjust Gain, Offset, Hue, and Saturation".
- Custom Color "is disabled when Console Mode is on" and "when Smart HDR is activated and HDR content is displayed".
- "When the monitor is processing HDR content, Preset Modes and Brightness will be disabled."

### Doing it in software instead

| Method | Quality | Cost | Problems |
|---|---|---|---|
| macOS's own True Tone matrix (probably already running for display 4) | Full colour adaptation, applied in the display pipeline. That pipeline dithers (`enableDither` = Yes). | Nothing for ddckeys | Cannot be tuned per monitor; includes Night Shift. |
| Gamma tables (`CGSetDisplayTransferByTable`), as SaintD1smas/TrueTone does | Each channel loses code range. At 5130 K blue keeps 70%, about 179 of 256 levels on an 8-bit link; dithering hides most banding. [inferred] | One call of microseconds per update | Shares the gamma table with f.lux, Lunar and BetterDisplay. ColorSync resets it on profile or display changes. Must be applied again after wake. |
| A different white point in the ICC profile | Right only for colour-managed apps | Assigning a profile redraws every window, which takes hundreds of ms [inferred] | Not suitable for continuous changes. |
| DDC gains | The monitor scales internally and the full input code range is kept | 3.4 ms on the DDC bus per write | Forces User 2. The monitor may save values to its memory. Must share the DDC queue with ddckeys' brightness writes. |

Every method makes white dimmer, because a warmer white on fixed primaries means less blue and green light. Peak white is 89% at 5130 K and 72% at 3530 K. Only gamma tables and the matrix also lose code values.

## 3. Cost measurements

**Method.** `sudo` asks for a password, so `powermetrics` could not run. These sources were used instead:
- the kernel's per-process counters (`proc_pid_rusage` with RUSAGE_INFO_V6): CPU time, package-idle wake-ups, interrupt wake-ups, energy in nJ. Activity Monitor's Energy and Idle Wake Ups columns come from the same counters.
- `/usr/bin/time -l`
- `top -stats pid,command,cpu,idlew,power`
- corebrightnessd's CPU time from `ps`

Five probes ran side by side for 180 s (01:39–01:42 UTC), on battery, with the usual background load (WindowServer at 31% CPU). Each read was `copyPropertyForKey:@"ColorRamp" andDisplay:4` from a dispatch timer with 10% leeway.

### Polling [measured]

| Probe | CPU | Wake-ups per minute | Average power | Per tick |
|---|---|---|---|---|
| No timer (control) | 0.0001% (0.17 ms in 180 s) | 0.3 | 2.3 µW | none |
| Empty 1 s timer | 0.0063% (11.3 ms) | 60 | 71 µW | 63 µs CPU, 71 µJ |
| Read every 1 s | 0.0169% (30.4 ms) | 60 | 232 µW | 169 µs CPU, 232 µJ |
| Read every 5 s | 0.0034% (6.2 ms) | 12 | 48 µW | 172 µs CPU, 242 µJ |
| Read every 30 s | 0.0008% (1.5 ms) | 3.7 | 11 µW | 248 µs CPU, 328 µJ |

- All wake-ups were interrupt wake-ups that joined other activity. None woke the chip from idle: package-idle wake-ups were 0 for every probe. On a fully idle Mac, each tick might do so. [inferred]
- `top`'s POWER column showed 0.0 for every probe, which is below its resolution.
- Peak memory footprint was 2.3–2.8 MB per whole probe process. The read path added 0.34 MB over the timer-only probe.
- corebrightnessd's side is about 25–28 µs of CPU per read (from the 20,000-read bursts). That is about 40 µJ if it runs as efficiently as the client. [inferred] I also compared 30 s at 10 reads a second against 30 s of nothing. corebrightnessd's own background work varied between 140 and 950 ms of CPU per 30 s, so the reads did not show.
- **Do polls stop the Mac from idling?** Not measurably here. For scale, a 10-second sample of the whole system gave these idle wake-ups: kernel_task 412, WindowServer 142, ghostty 36, a Chrome helper 32. DDCKeys today has about 30 interrupt wake-ups a minute (below). One read a second adds 60 a minute; one every 30 s adds 2.

### DDC writes [measured]

| Test | Time per write | CPU per write | Energy per write | Failures |
|---|---|---|---|---|
| 50 no-op writes of luminance (0x10 = current value), 100 ms apart, `IOAVServiceWriteI2C` | 3.41 ms average (2.67–4.04) | 73 µs | 24 µJ | 0 / 50 |
| 60-step blue gain ramp, 150 ms apart | 2.82 ms average (2.49–3.74) | — | — | 0 / 60 |
| 17 single preset and gain writes | 2.9–4.3 ms | — | — | 0 / 17 |
| `ddckeys set luminance <same value>` (whole CLI process) | 34.5 ms per run | 215 M instructions | — | 0 / 11 |

Luminance read the same before and after (6, then 0 in the later test).

### DDCKeys.app today [measured]

Over the same 180 s, DDCKeys.app used:
- 22.9 ms of CPU (0.013%)
- 1 package-idle wake-up and 90 interrupt wake-ups (30 a minute)
- 1.78 mJ (about 10 µW)

`ps` shows 0.0–0.1% CPU.

## 4. Impacts

### Mac battery

The battery holds 100 Wh, Apple's specification. At 01:45 it was discharging at 5.9 W (−522 mA at 11.36 V) with both displays on, which is about 17 hours per charge at that load.

| Design | Extra power, client + daemon | Battery per full charge |
|---|---|---|
| Read every 30 s | about 12 µW | about 0.1 s |
| Read every 5 s | about 56 µW | about 0.6 s |
| Read every 1 s | about 270 µW | about 3 s |
| DDC writes at 30–100 per hour | under 1 µW | negligible |

The daemon's share is inferred; the client numbers are measured. Even every second is invisible on the battery. The real reasons to poll slowly are tidiness and wake-ups. A 30 s poll on a utility-QoS timer with 10–20% leeway can be merged with other work. If App Nap delays a timer, that is harmless at this interval.

### Monitor power [inferred]

The monitor runs on mains power, so this does not affect the Mac. QD-OLED power follows the light each subpixel emits. At 5130 K, white is 89% as bright (green 87%, blue 70%), so a mostly white desktop uses somewhat less panel power. At 3530 K it uses noticeably less. The panel is rated 34 W typical and 39.2 W under Energy Star (user guide). Less drive on the blue emitters should also mean slightly less OLED wear.

### DDC wear [inferred]

Lunar's developer [writes](https://lunar.fyi/faq) that modern monitors keep DDC values in RAM and save them to flash only after certain events. He made millions of writes to an LG monitor; its memory chip outlived the backlight controller. Nothing is known for this Dell.

A careful design makes 30–100 writes an hour while the light changes and almost none in steady light, about 300–700 on a busy day. If every write did go to a 100,000-cycle EEPROM, that would last about 5–11 months. So:
- batch changes (wait for True Tone's ramp to end)
- cap writes per day (for example 500)
- avoid needless mode switches: select User 2 once, and leave it only when the feature turns off

### Visible steps and flicker

- One gain step changes white by Δu′v′ 0.0008–0.0022, which is below what anyone can see. [computed]
- A typical True Tone change (median Δu′v′ 0.0038) is 2–5 steps. Moving at most 2 steps every 5 s keeps each jump invisible. [inferred]
- A full True Tone swing (Δu′v′ 0.02) then takes about a minute, compared with True Tone's own 20 s.
- No flicker or blanking was reported by the system during the 60-step ramp: no reconfiguration and no hot-plug events. [measured] Whether the monitor shows an on-screen banner needs a look.
- Mode changes (6500K ↔ User 2) may cause a visible jump in the monitor's processing. Do them rarely.

### The ddckeys ICC profile

The ddckeys profile tells ColorSync that the monitor's white is D65. When the gains warm the white, ColorSync does not know about it, so every colour is shifted along with the white: the True Tone white is Δu′v′ 0.019 from D65, and 0.058 with Night Shift. That shift is the point of True Tone, and macOS's own matrix breaks the profile's assumption in the same way. It only matters for colour-critical work, where True Tone should be off anyway (Apple's advice), and the follower would then be off too. [inferred]

### Lid closed and display sleep

- **Lid closed** [inferred]: corebrightnessd has a separate message for "harmony available: %d (clamshell closed | external color ALS %s)". With the lid shut, True Tone for an external display needs a colour sensor in that display, as on Apple's monitors, and the Dell has none. Apple's page also says "with its lid open". So there is no True Tone value to follow. The built-in display leaves `CGGetOnlineDisplayList` and `CBDisplayList`. The follower should go back to 6500K (0x14 = 5).
- **Display sleep** [measured]: while the displays slept (02:00 UTC):
  - `CBDisplayList` = (1) and display 4's `ColorRamp` = null
  - `AggregatedLux` = 0.43
  - the Dell disappeared from DDC: no external `DCPAVServiceProxy`, and `ddckeys list` said "no external displays"

  The follower must stop on sleep and read again after wake. The monitor needs several seconds after wake before DDC answers.

### HDR [inferred from the manual and measured state]

The Dell is in SDR now: `NSScreen.maximumPotentialExtendedDynamicRangeColorComponentValue` is 1.0, against 16.0 on the built-in. With macOS HDR on, the Dell runs Smart HDR, and Dell's manual says preset modes and Custom Color are disabled while HDR content is shown. Gains would then be ignored or misapplied. The follower should pause and go back to 6500K whenever the Dell's EDR headroom is above 1.

### Night Shift

`ColorRamp` includes Night Shift. If ddckeys follows it, Night Shift follows too, so the Dell matches the MacBook screen. That is the right behaviour if macOS is not already colouring the Dell; if macOS is, both would be doubled.

## 5. Recommendation

### Step 1: one-minute eye check (decides everything)

1. Open a plain white window on each screen.
2. Open Control Centre → Display, or System Settings → Displays → the built-in display, and switch **True Tone** off. Watch the Dell for about 2 seconds.
   - If its white turns cooler (bluer) along with the MacBook's, **macOS already applies True Tone to the Dell**. Switch True Tone back on.
3. Do the same with **Night Shift**, which is a bigger change and easier to see.
4. Optional, for the open monitor question: run `ddckeys set blue 90`, look for an on-screen banner or a flash, then run `ddckeys set colorPreset 5` to undo it.

### Step 2a: if the Dell already follows

Do not build the DDC follower: it would double the effect. If the Dell's white looks slightly off from the MacBook's, the fix is a one-off adjustment, not live gains: for example a fixed User 2 trim, or the ICC white point.

### Step 2b: if the Dell does not follow, build it like this

**Source of the white point.**
- Use `BrightnessSystemClient copyPropertyForKey:@"ColorRamp" andDisplay:<Dell's CGDirectDisplayID>`, field `ColorRampWhitePointTarget`.
- If the Dell has no ramp, use the built-in's value (no display argument) with the EDID-primaries maths in section 2.
- Treat `ColorAdaptationEnabled` = 0 or `ColorAdaptationActive` = 0 as "go native".
- Load CoreBrightness with `dlopen` and look up the class and selectors at run time. If anything is missing or has the wrong type, fail closed (stay at 6500K).

**When to read.**
- Poll every 30 s on a utility-QoS dispatch timer with 10–20% leeway.
- Act only when `ColorRampTimestamp` has not changed for at least 25 s, so True Tone's own ramp has finished, and the target has moved by Δu′v′ ≥ 0.002.
- Optionally, use a `ColorRamp` notification as a trigger, then unsubscribe until the next read.

**Changing the monitor.**
- On first use, write 0x14 = 0x0C (User 2). Read 0x14 back until it reports 0x0C, and wait at least 1 s before the first gain write. 1 s is a guess between the measured points: writes 135 ms after a switch were lost and writes 5 s after were kept.
- Then move each gain toward its target by at most 2 steps every 5 s. Space writes at least 100 ms apart, send them through `DDCDisplay`'s existing serial queue, and read back once after each batch.
- Never write gains while the monitor is at 6500K: the monitor would switch to User 2 and drop the follow-up writes.

**Gain law.** Start with linear gains (100 · g). Add a "strength" trim in config (0–150%) so it can be matched against the MacBook by eye.

**Going back to native (0x14 = 5) and stopping.** Do this when:
- the feature is off in config
- True Tone is off
- the lid is closed (built-in not online)
- the displays sleep
- the Dell disconnects
- HDR is on for the Dell (EDR headroom above 1)

After wake or reconnect, wait about 10 s, read again and resume.

**Config.** For example:

```json
"trueTone": { "follow": false, "intervalSeconds": 30, "maxStepsPerUpdate": 2, "strength": 1.0, "maxWritesPerDay": 500 }
```

It should be off by default.

**Limits.** Gains cannot reproduce macOS's full colour adaptation, so saturated colours land within Δu′v′ 0.02 of where macOS would put them. Colour-critical work needs the feature off, as it needs True Tone off.

**Expected cost.**

| Item | Cost |
|---|---|
| CPU | under 0.001% (1.5 ms per 3 minutes) |
| Wake-ups | about 4 a minute on top of DDCKeys' current 30 |
| Power | about 12 µW for reads and under 1 µW for DDC |
| Battery | about 0.1 s per full charge, or 0.1 mWh per 8-hour day |
| DDC traffic | 30–100 writes an hour while the light changes, almost none when steady, at 3.4 ms each |
| Memory | about 0.3–0.5 MB more in DDCKeys.app |

## Appendix: how the numbers were taken

All probes were small Objective-C and C programs in `/tmp`, deleted afterwards. The commands below show the method.

```sh
# Class and method lists (objc runtime) and strings
dyld_info -section __TEXT __cstring /System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness
dyld_info -section __TEXT __oslogstring /System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness
# probe: objc_copyClassNamesForImage + class_copyMethodList for every CoreBrightness class

# Every readable BrightnessSystemClient property (1,931 candidate names from the strings; 147 answered)
# probe: [client copyPropertyForKey:name] and [client copyPropertyForKey:name andDisplay:4]

# True Tone history from corebrightnessd's own log
log show --last 72h --style compact --predicate 'process == "corebrightnessd" AND composedMessage CONTAINS "WP update: Harmony]"'

# Live debug view (ALS samples, thresholds)
log stream --level debug --style compact --predicate 'process == "corebrightnessd"'

# Cost: per-process counters before and after a 180 s run
# probe: proc_pid_rusage(getpid(), RUSAGE_INFO_V6, …) → ri_user_time + ri_system_time, ri_pkg_idle_wkups, ri_interrupt_wkups, ri_energy_nj
/usr/bin/time -l ./poll cb 1 180
top -l 36 -s 5 -stats pid,command,cpu,time,idlew,power -pid <pids>
ps -o time= -p <corebrightnessd pid>

# DDC no-op write cost (luminance written back to its current value, 50 times, 100 ms apart)
# probe: IOAVServiceWriteI2C(service, 0x37, 0x51, frame(03 10 00 <current>), 6), timed with clock_gettime_nsec_np

# Monitor test: guarded writes to 0x14 / 0x16 / 0x18 / 0x1A only; 34-code snapshot diff before and after each step;
# CGDisplayRegisterReconfigurationCallback for blanking or mode changes; restored with:
ddckeys set colorPreset 5 && ddckeys get colorPreset && ddckeys get red && ddckeys get green && ddckeys get blue
```
