# Control Center brightness slider for the AW3423DWF

Research, 5 December 2026. MacBook Pro M4 Max, macOS 27.2.1 (26B131), SIP on (`csrutil status`: enabled). Dell AW3423DWF on Port-USB-C@1 through a USB-C to DisplayPort cable.

Tags: **[verified]** = I ran it on this Mac and saw the result. **[read]** = read from Apple's binaries (disassembly, strings, symbols) without running it. **[cited]** = from a linked source. **[inference]** = my conclusion, not tested.

## Summary for Ash

**Can the native slider work for the Dell?** Yes, but not with ddckeys' code alone under your rules (no Apple entitlement request, no SIP/AMFI changes).

**Why it is greyed out.** macOS only enables the Display slider for an external monitor when two things exist:

1. The monitor's EDID has a DisplayID "ContainerID" (a UUID).
2. A USB HID "Monitor Control" device (usage page 0x80) with a VESA Brightness control (0x82/0x10) reports the same UUID as its USB container ID.

Apple's Studio Display has both. The slider then sends brightness to that HID device. The Dell has neither, so macOS reports "can't change brightness" for it and Control Center greys the slider out.

**What I proved on your Mac.**

- I can add the ContainerID from user space. I gave the Dell a "virtual EDID" through the same private IOKit call Candela uses. No root and no entitlement were needed. WindowServer saw the Dell unplug and replug within 0.3 s, so the picture blanked briefly. **[verified]**
- The ContainerID alone does not enable the slider. `DisplayServicesCanChangeBrightness` for the Dell stayed 0. **[verified]**
- The missing part is the HID device. A software HID device needs Apple's restricted entitlement `com.apple.developer.hid.virtual.device`. Without it, creation fails. With the entitlement added through ad-hoc signing, macOS kills the program at launch (AMFI). **[verified]**
- Candela, a €3.49 app (€9.99 after 12 December), does exactly this. It has an Apple-granted entitlement, is signed with Developer ID and is notarized. **[verified with codesign on the downloaded copy, not installed]**

**What is left without the entitlement or SIP changes**, best first:

| # | Route | Native? | Safety | Effort |
|---|---|---|---|---|
| 1 | HDR mode on the Dell (**tested: does not work**) | macOS reports the Dell as not HDR-capable (`HDRsupported=0`), so HDR mode can't be turned on and the slider stays disabled. | — | — |
| 2 | ddckeys menu-bar slider in Control Center style, plus the native HUD it already shows | Looks native; it is not the system slider | Safe | Small |
| 3 | ddckeys Control Center control (buttons or toggle only; macOS 27 has no slider control) | Lives in Control Center, but no slider | Safe | Medium (needs a widget extension target) |
| 4 | Small USB microcontroller that acts as a "Monitor Control" HID device, plus the ContainerID, with ddckeys forwarding slider changes over DDC | Fully native: slider, keys and HUD | Safe; no entitlement, no SIP change | High, untested |
| 5 | Make the Dell follow the built-in display's slider (BetterDisplay and Lunar "sync") | Native slider, but it moves both screens | Safe | Small |
| — | Buy Candela | Fully native | Third-party closed source; needs Accessibility | None |

Routes Ash ruled out: requesting the entitlement from Apple, and turning off SIP/AMFI. Both are covered briefly at the end for completeness.

**Results (5 Dec, 14:31):** the Dell is back to its real EDID at 3440×1440@165 Hz with DDC working, and the HDR test failed: macOS treats the Dell as not HDR-capable, so HDR mode never turned on and the slider stayed disabled. See "Test 2" and "Restore and final state".

---

## 1. Why the slider is disabled

### Who decides

- Control Center's display module (`ControlCenter.framework`) has a `DisplayDevice.hasBrightnessControl` trait. It reads brightness through `DisplayServicesGetBrightness` / `DisplayServicesSetBrightnessSmooth` and CoreBrightness's `DisplayServicesClient`. Its strings include `DisplayServicesCanChangeBrightness`. **[read]** (`dyld_info -imports` and `-section __TEXT __cstring` on `/System/Library/PrivateFrameworks/ControlCenter.framework`)
- `DisplayControls.appex` inside ControlCenter.app is only the Night Shift, True Tone, Dark Mode and display-sleep WidgetKit controls. It is sandboxed and holds `com.apple.private.SkyLight.displaycontrol`. **[read]**
- `DisplayServices.framework` asks corebrightnessd through `DisplayServicesClient`. corebrightnessd asks WindowServer's CoreDisplay. **[read]**

### What macOS reports for each display **[verified]**

Probe: `DisplayServicesCanChangeBrightness`, `DisplayServicesGetBrightness`, and `-[DisplayServicesClient copyPropertyForKey:andDisplay:]`.

```
display 1 (built-in)   DSCanChange=1 DSGet r=0 b=0.306 DSIsBuiltIn=1 DSIsSmart=1
display 4 (AW3423DWF)  DSCanChange=0 DSGet r=1000 b=-1.000
   client DisplayServicesCanChangeBrightness = (nil)
```

corebrightnessd (`BrightnessSystemClient copyPropertyForKey:@"CBDisplayInfo"`) lists only display 1. In `StatusInfo`, the Dell's UUID has only a `ColorModule` (Night Shift and True Tone), with no brightness module. **[verified]**

IORegistry: the Dell's `dispext0` `IOMobileFramebufferShim` has a fixed `IOMFBBrightnessLevel = 65536`. Its `BacklightMatching` asks for `backlight-control=Yes`, which only `AppleARMBacklight` (the built-in panel) provides. **[verified]** (`ioreg -r -c IOMobileFramebufferShim -l`)

### The code path that enables external brightness **[read]**

1. WindowServer's CoreDisplay runs `CoreDisplay::Display::InitializeBrightnessControl()` when it creates or rebuilds a display. It is called from `CoreDisplay_CreateDisplayForCGXDisplayDevice` and `MPRebuildDevice`.
2. That calls `CoreDisplay_CopyDisplayContainerID()`. This reads `ContainerID` from `_IODisplayCreateInfoDictionary`, which takes it from the EDID. The parser walks EDID extension blocks with tag `0x70` (DisplayID) and looks for data block tag `0x29`, revision 0, 16-byte payload: a DisplayID 2.0 ContainerID.
3. If there is a ContainerID, it calls `DSBrightnessExternalCreate(containerID)` from `DSExternalDisplay.framework`. That function:
   - Matches `IOHIDDevice` services with `DeviceUsagePage` 0x80 (Monitor) and `DeviceUsage` 0x01 (Monitor Control).
   - Keeps the one whose `kUSBContainerID` (searched up the parents) equals the display's ContainerID.
   - Retries up to 30 times, 100 ms apart.
   - Then opens the device and uses its feature element 0x82/0x10 (VESA Virtual Controls, Brightness) for get and set. It logs `Brightness element: min = %ld, max = %ld, exponent = %u, scale = %f`.
4. Without that device there is no brightness adaptor. `DisplayServicesCanChangeBrightness` stays false, and Control Center greys out the slider.

There is also an older path in CoreBrightness: `+[CBDisplayModuleHIDLegacy supportsBrightnessControlForDisplayWithVID:andPID:]`. It is hard-coded to vendor 0x610 (Apple) with product IDs 0x9226–0x9236, which are Apple's old Thunderbolt and LED Cinema displays. That path is also HID-based. **[read]** (lldb disassembly)

The Dell's EDID is 384 bytes: base block, CTA-861 and DisplayID 1.2 (timings only). It has no ContainerID, so step 3 never runs. **[verified]** (`IOAVServiceCopyEDID`)

---

## 2. What other apps do

| App | What it does for the system slider | Source |
|---|---|---|
| BetterDisplay | Can't enable it. The maintainer says the Control Center slider "only works with displays that support Apple's native brightness control methods (Apple displays, LG-Apple displays and with Sequoia third party displays in HDR mode for software SDR peak brightness adjustment)… there is no feasible way to change how the slider works." BetterDisplay can make externals follow the built-in display's slider over DDC ("Synchronize changes triggered externally"). | [#3188](https://github.com/waydabber/BetterDisplay/issues/3188), [external automatic brightness guide](https://betterdisplay.pro/guide/tutorials/external-automatic-brightness/) |
| Lunar | "Apple Native" means DisplayServices on Apple displays only. Other monitors use DDC; it can sync to the built-in display. No system slider for third-party monitors. | [lunar.fyi](https://lunar.fyi/), [FAQ](https://lunar.fyi/faq) |
| MonitorControl | Never worked; since macOS 26 it can't show the native OSD either. | [#1798](https://github.com/MonitorControl/MonitorControl/issues/1798), [Reddit write-up by Candela's author](https://www.reddit.com/r/MacOS/comments/1y7ggwd/make_any_external_monitor_feel_like_an_apple/) |
| **Candela** 1.3.2 (livoni.software, Nov 2026) | **Works.** "Candela … creates a virtual brightness device for each external display. macOS treats it like a built-in display… passes the changes on to the display over DDC/CI and gives macOS an adjusted EDID, so the slider is linked to the right display." | [product page](https://livoni.software/candela/) |

What I checked in Candela's downloaded DMG. I mounted it read-only and did not install it. **[verified]**

```
codesign -dvv:  Authority=Developer ID Application: Sebastian Livoni (6HH7K3R53J)
                Notarization Ticket=stapled, flags=0x10000(runtime)
entitlements:   com.apple.developer.hid.virtual.device = true
                (also in Contents/embedded.provisionprofile, profile "Candela")
spctl -a -vv:   accepted, source=Notarized Developer ID
imports:        IOHIDUserDeviceCreateWithProperties, IOHIDUserDeviceRegisterGetReportBlock/SetReportBlock,
                IOAVServiceCopyEDID, IOAVServiceReadI2C/WriteI2C; dlsym("IOAVServiceSetVirtualEDIDMode")
strings:        VirtualEDIDKeeper, VirtualBrightnessDevice, "has its own ContainerID (native brightness?)",
                "virtual EDID: could not add a ContainerID block to the …",
                "macOS accepted the brightness but didn't send it to the virtual device; setting it directly
                 from now on (macOS's slider won't follow)"
```

Its disassembly calls the virtual-EDID function with `(service, 1, edidData)` to apply and `(service, 0, NULL)` to restore. That is the same design as section 1: an entitled virtual HID device plus a ContainerID EDID. It shows Apple grants this entitlement to individual developers. **[read]**

---

## 3. Mechanisms and verdicts

### (a) Make macOS believe the Dell supports brightness from user space

- **EDID ContainerID through a virtual EDID: works but is not enough.** See Test 1. **[verified]**
- **EDID ContainerID through a `/Library/Displays` override file: probably works, not tested.** CoreDisplay's `_IODisplayCreateInfoDictionary` reads `/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-10ac/DisplayProductID-a215`. It applies an `edid-patches` array of `{offset, data}` entries. It can grow the EDID up to 32 KB, fixes every 128-byte block checksum, and parses the ContainerID from the patched bytes. **[read]**
  - This would give the ContainerID without the blanking virtual-EDID step, and it would survive reconnects. **[inference]**
  - It needs admin rights once. `/Library` is not SIP-protected; `/Library/Displays` does not exist yet.
  - It is still useless without route 4's HID device.
- **Setting IORegistry properties such as `IOMFBBrightnessLevel` or `backlight-control`: no.** The brightness backend is chosen by the HID-device lookup above, not by a framebuffer property. I only read properties; I did not try writing them.

### (b) DriverKit or system extension brightness backend

A HID DEXT that publishes a Monitor Control device would satisfy step 3. It needs Apple-granted DriverKit entitlements (`com.apple.developer.driverkit`, `.family.hid.device`), Developer ID signing and a user-approved system extension. Apple's DTS engineer says a CoreHID virtual device and a HID DEXT "architecturally … work in EXACTLY the same way". **[cited]** ([HID Entitlement Configuration Guide](https://developer.apple.com/forums/thread/843327))

**Verdict:** needs an Apple approval, which Ash ruled out.

### (c) Code injection into ControlCenter, WindowServer or corebrightnessd

These are platform binaries. Injecting into them needs SIP off and library validation/AMFI relaxed. Even then, the cleaner fix is still a fake HID device.

**Verdict:** ruled out by Ash. Report only.

### (d) Mirror the built-in display's slider

`DisplayServicesRegisterForBrightnessChangeNotifications(1, …)` delivers every built-in brightness change to an unprivileged process, including auto-brightness ramps every ~8 ms. **[verified]** (probe `dswatch`)

```
register display 1 -> 0
1796435592.326 display=1 DisplayServicesBrightness {     value = "0.2312016"; }
1796435592.334 display=1 DisplayServicesBrightness {     value = "0.2311802"; }
```

ddckeys could forward these values to the Dell over DDC. This is what BetterDisplay's group sync and Lunar's sync mode do. The catch: the built-in screen moves too, and ambient-light changes move the Dell.

**Verdict:** works today; not what Ash asked for.

### (e) Third-party Control Center control

The macOS 27.2 SDK's WidgetKit has only `ControlWidgetButton` and `ControlWidgetToggle` (plus `ControlValueProvider` and `ControlPushHandler`). There is no slider or stepper control. **[verified]** (`grep` of the `WidgetKit` and `SwiftUI` `.swiftinterface` files in Xcode 27.2)

ddckeys could add "Brighter" and "Dimmer" buttons, or a preset toggle, to Control Center. It needs a widget extension target, which means an Xcode project; plain SwiftPM can't build an `.appex`. Apple Development signing is enough for Ash's own Mac.

**Verdict:** possible, but not a slider.

### (f) Already-signed third-party virtual HID drivers

- **Karabiner-DriverKit-VirtualHIDDevice: can't be used.** Its report descriptors are compiled into the DEXT: keyboard, consumer, Apple top case, LED and pointing. There is no Monitor page and no way to set `kUSBContainerID`. Its daemon only accepts keyboard and pointing reports from root clients. **[read]** ([VirtualHIDKeyboard.cpp](https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice/blob/main/src/DriverKit/Karabiner-DriverKit-VirtualHIDDevice/org_pqrs_Karabiner_DriverKit_VirtualHIDKeyboard.cpp), [README](https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice))
- I found no signed driver that lets another app publish an arbitrary HID descriptor. That would bypass the entitlement Apple uses to gate this. Candela's device lives inside Candela's own process.

### (g) Hardware route: a USB "Monitor Control" device (no entitlement, no SIP)

Apple DTS: "the system itself doesn't really differentiate between a standard USB HID device [and] a software-only HID device." **[cited]** (same forum thread)

So a small USB microcontroller board (RP2040 or ESP32-S3 with TinyUSB, about $5) can play the HID device's part:

1. It enumerates as USB HID with usage page 0x80/0x01 and a feature report for 0x82/0x10 brightness, with nits units.
2. Its BOS descriptor carries a USB Container ID capability equal to the UUID ddckeys puts in the Dell's EDID. The EDID change is made through the virtual EDID on each connect, or once through a `/Library/Displays` override.
3. macOS should then enable the slider, brightness keys and HUD for the Dell. Slider moves arrive at the board as HID SET_REPORT.
4. ddckeys reads the new value with `DisplayServicesGetBrightness` or the brightness-change notification for the Dell, then writes DDC 0x10. The board just stores the value.

Each step matches the code in section 1, but nothing here is tested. **[inference]**

Open questions:

- Does IOUSBHostFamily publish `kUSBContainerID` as the string form that `DSBrightnessExternalCreate` compares with `CFUUIDCreateFromString`?
- What nits range and unit exponent does CoreDisplay expect?

Effort: firmware plus ddckeys changes; a few days.

---

## 4. Tests on this Mac

Probes are in `/tmp/ccslider`. Only the ones needed for the handover were kept; the rest were deleted. None wrote VCP 0x04, 0x05, 0x08, 0x60 or 0xD6. The only DDC write any of them makes is 0x10 (luminance), and they put it back afterwards.

### Test 1: ContainerID EDID alone **[verified]**

Steps:

1. `vedid dump` saved the real EDID with `IOAVServiceCopyEDID`: 384 bytes, blocks `[1]=CTA-861 [2]=DisplayID`.
2. `vedid build` appended a 128-byte block: `70 20 13 00 00 | 29 00 10 <16-byte UUID> | checksum` (DisplayID 2.0, ContainerID data block). It set the base block's extension count to 3 and fixed both checksums. Bytes 0–125 and the old extension blocks were checked to be unchanged.
3. `vedid apply` called `IOAVServiceSetVirtualEDIDMode(av, 1, edid)` on the external `DCPAVServiceProxy`. It returned `0x0` in 0.24 s. The binary had only clang's automatic ad-hoc linker signature, no entitlements, and ran without root.

Result 12 s later:

```
vedid: len=512 … ext=3 blocks: [1]=0x02(CTA-861) [2]=0x70(DisplayID) [3]=0x70(DisplayID)
EDID == patched
infodict display 4:     ContainerID = "714FC5EE-D517-4E77-B639-EC24B22C0F3C";
display 4 vendor=4268 model=41493 builtin(CG)=0 | DSCanChange=0 DSGet r=1000 b=-1.000
"IOMFBBrightnessLevel" = 65536
Resolution: 3440 x 1440, UI Looks like: 3440 x 1440 @ 165.00Hz
```

WindowServer log at apply time:

```
01:53:40.482 Display 4 hot plug 0
01:53:40.484 [ Display:HDR ] Not populating capabilities for external display 4 set to sdr mode and brightness slider support is enabled.
01:53:40.773 Display 4 hot plug 1
01:53:42.230 (IOMobileFramebuffer) SwapSetUserLuminanceAdjustmen: Brightness control is not enabled
```

**Conclusion:** the ContainerID reached CoreDisplay's display info, but with no matching HID device the Dell still had no brightness backend. The slider stays disabled.

### Test 1b: software HID device without the entitlement **[verified]**

- `IOHIDUserDeviceCreateWithProperties` with a Monitor Control descriptor (0x80/0x01, feature 0x82/0x10) and `kUSBContainerID` returned `NULL`.
- The same binary, ad-hoc signed with `com.apple.developer.hid.virtual.device`, was killed at launch (exit 137). amfid logged: `The file is adhoc signed but contains restricted entitlements`.
- Ash's installed provisioning profiles (iOS team profiles only) don't carry it.
- The kernel check is in `IOHIDResourceDeviceUserClient::initWithTask`. It requires `com.apple.hid.manager.user-access-device` (Apple-only) or `com.apple.developer.hid.virtual.device`. **[cited]** ([IOHIDResourceUserClient.cpp](https://github.com/apple-oss-distributions/IOHIDFamily/blob/main/IOHIDFamily/IOHIDResourceUserClient.cpp))

### Lock and reconnect episode

- At 01:57:12, loginwindow logged `lockScreenImmediateFromTouchIDPress`: Ash pressed Touch ID to lock the Mac.
- This happened 1 s before my next step, a session-only mode switch to 100 Hz to force CoreDisplay to rebuild the display.
- The displays slept. The Dell went `hot plug 0` and dropped off USB-C: `Port-USB-C@1 ConnectionActive=No`, no external `DCPAVServiceProxy`.
- `caffeinate -u` woke only the built-in panel.
- The restore (virtual-EDID mode 0, 165 Hz) waited until the monitor came back. See "Restore and final state".

### Test 2: HDR mode

**Ran on 5 Dec at 14:31. Result: no slider.** **[verified]**

- Before and after `SLSDisplaySetHDRModeEnabled(dell, true)`: `HDRsupported=0 HDRenabled=0 DSCanChange=0 DSGet r=1000 b=-1`. macOS does not consider the Dell HDR-capable on this connection, so HDR mode never turned on, and `DisplayServicesCanChangeBrightness` stayed 0.
- DDC luminance still works: wrote 16, read back 16, then restored 6.
- HDR off and the final mode: 3440×1440 @ 165 Hz (mode id 88).

Why macOS thinks the Dell can't do HDR is not investigated here. Possible causes: the monitor's own Smart HDR setting, or what its EDID advertises over this USB-C to DisplayPort link. **[inference]**

The original reasoning for the test:

Why it is worth running:

- SkyLight has `[ Display:HDR ] Enabled brightness slider for display %x with range (%g - %g) MidNits %g` in `WS::Displays::SLCADisplay::create_brightness_control_state()`. **[read]**
- At Test 1, SkyLight logged for the Dell: `Not populating capabilities for external display 4 set to sdr mode and brightness slider support is enabled.` **[verified]**
- BetterDisplay's maintainer says the same: third-party displays in HDR mode get a software SDR brightness slider. **[cited]**

So in HDR mode, macOS should give the Dell a real slider that dims SDR content in software. **[inference]**

`/tmp/ccslider/hdr-test.sh` checks this end to end and prints each result:

1. Refuses to run unless the Dell is online and its EDID matches the saved original `edid.orig.bin`.
2. `hdrprobe on` calls `SLSDisplaySetHDRModeEnabled(dell, true)`, then waits 10 s.
3. `hdrprobe status` prints `HDRenabled`, `DSCanChange` and `DSGet`. `DSCanChange=1` proves the slider is enabled for the Dell.
4. If `DSGet` returns a value, the slider value is readable from user space by polling `DisplayServicesGetBrightness`.
5. `dswatch` registers `DisplayServicesRegisterForBrightnessChangeNotifications` on the Dell. Meanwhile `hdrprobe slider 0.30` does what a slider drag does: `DisplayServicesSetBrightness`. Then the slider goes back to its old value. A non-zero `notifications for display 4` count proves ddckeys could be told about slider moves without polling.
6. Writes DDC luminance ±10, reads it back and puts it back. This shows whether the monitor accepts DDC brightness in HDR mode, so whether ddckeys' keys keep working there. The AW3423DWF may lock brightness in its HDR modes.
7. On exit, even after an error:
   - turns HDR off (`SLSDisplaySetHDRModeEnabled(dell, false)`)
   - restores the luminance
   - sets mode id 88 (3440×1440@165) if the Dell isn't already in it
   - prints the final mode, `ddckeys list` and the luminance

If step 5 works, ddckeys could forward HDR-slider moves to DDC. Two problems remain:

- macOS would still apply its own software dimming at the same time.
- HDR mode replaces Ash's calibrated SDR setup (OSD Standard + ICC profile).

**[inference]**

### Restore and final state

**Done on 5 Dec at 14:31.** `restore-watch.sh` reported `EDID == original` with no ContainerID, the mode is back at 3440×1440 @ 165 Hz, and `ddckeys list` shows the AW3423DWF with DDC. **[verified]** The virtual EDID did not survive the monitor going off: by the time the monitor came back, the EDID was already the original. The 100 Hz session mode did survive and was restored to 165 Hz.

Earlier state: at the lock (01:57:12) the virtual EDID with the ContainerID was still applied. A session-only 100 Hz mode had been requested about 1 s after the lock. The monitor's luminance was never written; TrueToneResearch last read 0x14=5, gains 100/100/100, luminance 0, contrast 75.

Whether the virtual EDID survives the monitor going off is unknown. Candela re-applies its EDID after reconnects ("VirtualEDIDKeeper"), which suggests it does not. **[inference]**

#### Handover

1. Turn the Dell on and unlock the Mac.
2. Run `/tmp/ccslider/restore-watch.sh`. It waits up to 25 minutes for the Dell, then:
   - Reads the EDID with `vedid dump`.
   - If the EDID is not the saved original, runs `vedid restore` (`IOAVServiceSetVirtualEDIDMode(av, 0, NULL)`). The picture blanks once.
   - Sets mode id 88 (3440×1440@165) if needed.
   - Prints `checks.sh` (EDID, ContainerID, DisplayServices, corebrightnessd and the mode), `ddckeys list` and the luminance.

   Expected: `EDID == original`, `ContainerID lines: 0`, `3440 x 1440 @ 165.00Hz`, `AW3423DWF … DDC`, `0 (max 100)`.
3. Optionally run `/tmp/ccslider/hdr-test.sh` (Test 2).

If anything is left over, a restart clears both the virtual EDID (the display coprocessor restarts) and the session-only mode. Unplugging and replugging the monitor very likely clears them too. **[inference]**

Kept in `/tmp/ccslider` for this, with sources:

- `vedid`, `modeswitch`, `hdrprobe`, `dswatch`, `dsprobe`, `infodict`, `cbinfo`
- `checks.sh`, `restore-watch.sh`, `hdr-test.sh`
- `edid.orig.bin` (the Dell's real 384-byte EDID) and `edid.patched.bin`

Delete the folder afterwards.

---

## 5. Routes Ash ruled out (for completeness)

- **Apple's HID Virtual Device entitlement.**
  - Request: Account Holder → Certificates, Identifiers & Profiles → Identifiers → the App ID → **Capability Requests** → "HID Virtual Device". Approved managed capabilities are then enabled on the App ID and included in new profiles. **[cited]** ([Capability Requests](https://developer.apple.com/help/account/capabilities/capability-requests/), [Provisioning with managed capabilities](https://developer.apple.com/help/account/reference/provisioning-with-managed-capabilities))
  - Turnaround: Apple DTS said in September 2026 that requests are "taking a while at the moment". One request was still "Submitted" after 2.5 months. **[cited]** ([forum thread 845599](https://developer.apple.com/forums/thread/845599))
  - Apple notes some managed entitlements are granted only for certain distribution types. Candela shows it can be granted for Developer ID.
  - Keyboard, mouse or touchpad virtual devices also trigger an Accessibility prompt. **[cited]** ([forum thread 822647](https://developer.apple.com/forums/thread/822647))
- **SIP/AMFI off.** Not done, as instructed. Typical steps on Apple silicon:
  1. In Recovery, use Startup Security Utility to choose Reduced Security.
  2. Run `csrutil disable`.
  3. Run `sudo nvram boot-args="amfi_get_out_of_my_way=1"` and restart.

  That would let an ad-hoc-signed ddckeys hold the entitlement, or let code inject into WindowServer. The cost:
  - System Integrity Protection is off.
  - AMFI no longer enforces restricted entitlements or library validation for any process, so any program can claim any entitlement.
  - It must be kept that way permanently for the slider to keep working.
  - Each macOS update needs re-checking. **[inference]**
