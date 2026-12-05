# Display profiles

## AW3423DWF-ddckeys-D65-2.2.icc

An ICC v4 profile for the Dell Alienware AW3423DWF in its native (full) gamut. It is opinionated, not measured: it has not been checked with a colorimeter.

| | macOS automatic profile | This profile |
|---|---|---|
| Primaries | from the monitor's EDID | same, from the monitor's EDID |
| White point | EDID (0.3125, 0.3281) | exact D65 (0.3127, 0.3290) |
| Tone curve | gamma 1.96 | **gamma 2.2** |

The main difference is the tone curve. macOS assumes gamma 1.96, but the monitor's own EDID declares 2.2, the usual target for SDR. If the panel follows 2.2, the automatic profile makes macOS send darker values than it should, so mid-tones and shadows come out too dark and colours look heavier. With this profile, 50% sRGB grey is sent as 0.496 instead of 0.456.

Use it with the monitor set to:
- Preset mode **Standard** (native gamut, not Creator with sRGB or DCI-P3, which would double-map colours)
- Colour temperature **6500K** (`ddckeys set colorPreset 5`)

### Install

```sh
cp profiles/AW3423DWF-ddckeys-D65-2.2.icc ~/Library/ColorSync/Profiles/
swift profiles/assign_profile.swift <display-uuid> ~/Library/ColorSync/Profiles/AW3423DWF-ddckeys-D65-2.2.icc
```

Undo: System Settings → Displays → the monitor → Color profile → AW3423DWF.

### Rebuild

```sh
profiles/make_icc.py profiles/AW3423DWF-ddckeys-D65-2.2.icc \
  --name "AW3423DWF ddckeys (native, D65, 2.2)" \
  --red 0.70703125 0.2841796875 --green 0.2451171875 0.7158203125 --blue 0.146484375 0.052734375
```

`make_icc.py` builds a matrix/TRC profile for any display from its chromaticities, white point and gamma, with no dependencies. For real accuracy, measure the display with a colorimeter (DisplayCAL or Calibrite PROFILER) instead.
