// Assigns an ICC profile to a display for the current user: swift assign_profile.swift <display-uuid> <profile.icc>
// Find the display UUID with `ddckeys list`. Undo: System Settings > Displays > Color profile.
import AppKit
import ColorSync
_ = NSApplication.shared; _ = CGMainDisplayID()
let uuidStr = CommandLine.arguments[1], path = CommandLine.arguments[2]
let uuid = CFUUIDCreateFromString(nil, uuidStr as CFString)!
let url = URL(fileURLWithPath: path) as CFURL
let profiles: [CFString: Any] = [kColorSyncDeviceDefaultProfileID.takeUnretainedValue(): url, kColorSyncProfileUserScope.takeUnretainedValue(): kCFPreferencesCurrentUser]
let ok = ColorSyncDeviceSetCustomProfiles(kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid, profiles as CFDictionary)
print("assigned:", ok)
