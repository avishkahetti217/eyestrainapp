import AppKit

// Diagnostic: `EyeRest --check-meeting` prints what the meeting detector sees and exits.
if CommandLine.arguments.contains("--check-meeting") {
    Prefs.registerDefaults()
    print("Zoom/Meet app signal :", MeetingDetector.meetingAppReason() ?? "none")
    print("Camera in use        :", MeetingDetector.isCameraInUse())
    print("Microphone in use    :", MeetingDetector.isMicrophoneInUse())
    print("Window-title access  :", MeetingDetector.hasWindowTitleAccess)
    print("=> Meeting detected  :", MeetingDetector().detect() ?? "no")
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // menu bar app: no Dock icon
    withExtendedLifetime(delegate) { app.run() }
}
