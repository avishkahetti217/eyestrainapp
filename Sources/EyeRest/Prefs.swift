import Foundation

/// UserDefaults keys. SwiftUI settings use @AppStorage with these keys;
/// the break engine reads them live via `Prefs`, so changes apply immediately.
enum Key {
    static let workMinutes        = "workMinutes"
    static let breakSeconds       = "breakSeconds"
    static let longBreakEnabled   = "longBreakEnabled"
    static let longBreakEvery     = "longBreakEvery"
    static let longBreakMinutes   = "longBreakMinutes"
    static let message            = "breakMessage"
    static let allowSkip          = "allowSkip"
    static let allowPostpone      = "allowPostpone"
    static let warningEnabled     = "warningEnabled"
    static let warningSeconds     = "warningSeconds"
    static let playSound          = "playSound"
    static let soundName          = "soundName"
    static let idleResetMinutes   = "idleResetMinutes"
    static let showTimerInMenuBar = "showTimerInMenuBar"
    static let detectCamera       = "detectCamera"
    static let detectMicrophone   = "detectMicrophone"
    static let detectMeetingApps  = "detectMeetingApps"
    static let excludedApps       = "excludedApps"   // newline separated bundle IDs
    static let blinkEnabled       = "blinkEnabled"
    static let blinkMinutes       = "blinkMinutes"
    static let hasLaunchedBefore  = "hasLaunchedBefore"
}

enum Defaults {
    static let message = "Look away at something about 20 feet (6 metres) away"
}

enum Prefs {
    private static var d: UserDefaults { .standard }

    static func registerDefaults() {
        d.register(defaults: [
            Key.workMinutes: 20,
            Key.breakSeconds: 20,
            Key.longBreakEnabled: false,
            Key.longBreakEvery: 3,
            Key.longBreakMinutes: 5,
            Key.message: Defaults.message,
            Key.allowSkip: true,
            Key.allowPostpone: true,
            Key.warningEnabled: true,
            Key.warningSeconds: 10,
            Key.playSound: true,
            Key.soundName: "Glass",
            Key.idleResetMinutes: 5,
            Key.showTimerInMenuBar: true,
            Key.detectCamera: true,
            Key.detectMicrophone: true,
            Key.detectMeetingApps: true,
            Key.excludedApps: "",
            Key.blinkEnabled: false,
            Key.blinkMinutes: 10,
        ])
    }

    static var workMinutes: Int       { max(1, d.integer(forKey: Key.workMinutes)) }
    static var breakSeconds: Int      { max(5, d.integer(forKey: Key.breakSeconds)) }
    static var longBreakEnabled: Bool { d.bool(forKey: Key.longBreakEnabled) }
    static var longBreakEvery: Int    { max(2, d.integer(forKey: Key.longBreakEvery)) }
    static var longBreakMinutes: Int  { max(1, d.integer(forKey: Key.longBreakMinutes)) }
    static var message: String {
        let m = d.string(forKey: Key.message)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return m.isEmpty ? Defaults.message : m
    }
    static var allowSkip: Bool        { d.bool(forKey: Key.allowSkip) }
    static var allowPostpone: Bool    { d.bool(forKey: Key.allowPostpone) }
    static var warningEnabled: Bool   { d.bool(forKey: Key.warningEnabled) }
    static var warningSeconds: Int    { max(3, d.integer(forKey: Key.warningSeconds)) }
    static var playSound: Bool        { d.bool(forKey: Key.playSound) }
    static var soundName: String      { d.string(forKey: Key.soundName) ?? "Glass" }
    static var idleResetMinutes: Int  { d.integer(forKey: Key.idleResetMinutes) }
    static var showTimerInMenuBar: Bool { d.bool(forKey: Key.showTimerInMenuBar) }
    static var detectCamera: Bool     { d.bool(forKey: Key.detectCamera) }
    static var detectMicrophone: Bool { d.bool(forKey: Key.detectMicrophone) }
    static var detectMeetingApps: Bool { d.bool(forKey: Key.detectMeetingApps) }
    static var blinkEnabled: Bool     { d.bool(forKey: Key.blinkEnabled) }
    static var blinkMinutes: Int      { max(1, d.integer(forKey: Key.blinkMinutes)) }

    static var excludedApps: [String] {
        get { (d.string(forKey: Key.excludedApps) ?? "").split(separator: "\n").map(String.init) }
        set { d.set(newValue.joined(separator: "\n"), forKey: Key.excludedApps) }
    }
}
