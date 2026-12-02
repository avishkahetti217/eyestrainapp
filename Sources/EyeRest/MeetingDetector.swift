import AppKit
import CoreAudio
import CoreMediaIO
import CoreGraphics

/// Detects whether the user is in a call / meeting (Zoom, Google Meet, Teams, FaceTime, …)
/// so that break screens are never shown on top of a meeting.
///
/// Signals used (each can be toggled in Settings):
///  1. Meeting apps: Zoom's in-meeting process (`CptHost`), and Google Meet / Zoom
///     meeting window titles (titles need Screen Recording permission; optional).
///  2. Camera in use by any app (CoreMediaIO) – catches Meet, Zoom, Teams, FaceTime, Slack…
///  3. Microphone in use by any app (CoreAudio) – catches calls with the camera off.
///  4. User-excluded apps that are frontmost (e.g. Keynote while presenting).
struct MeetingDetector {

    /// Returns a human-readable reason if a meeting is detected, otherwise nil.
    func detect() -> String? {
        if Prefs.detectMeetingApps, let reason = Self.meetingAppReason() { return reason }
        if Prefs.detectCamera, Self.isCameraInUse() { return "Camera in use" }
        if Prefs.detectMicrophone, Self.isMicrophoneInUse() { return "Microphone in use" }
        if let front = NSWorkspace.shared.frontmostApplication,
           let id = front.bundleIdentifier,
           Prefs.excludedApps.contains(id) {
            return "\(front.localizedName ?? id) is active"
        }
        return nil
    }

    // MARK: - Meeting apps

    static func meetingAppReason() -> String? {
        let procs = runningProcessNames()
        if procs.contains("CptHost") || procs.contains("caphost") { return "Zoom meeting" }

        guard let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return nil }
        for w in windows {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let title = w[kCGWindowName as String] as? String, !title.isEmpty else { continue }
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            if title.hasPrefix("Meet - ") || title.hasPrefix("Meet – ") || title.contains("meet.google.com") {
                return "Google Meet"
            }
            if owner == "zoom.us", title.hasPrefix("Zoom Meeting") || title.hasPrefix("Zoom Webinar") {
                return "Zoom meeting"
            }
        }
        return nil
    }

    /// Short (≤16 char) names of all running processes via sysctl.
    static func runningProcessNames() -> Set<String> {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
        size = procs.count * stride
        guard sysctl(&mib, 4, &procs, &size, nil, 0) == 0 else { return [] }
        var names = Set<String>()
        for i in 0..<(size / stride) {
            let comm = procs[i].kp_proc.p_comm
            let capacity = MemoryLayout.size(ofValue: comm)
            let name = withUnsafeBytes(of: comm) { raw -> String in
                let bytes = raw.prefix(capacity).prefix(while: { $0 != 0 })
                return String(decoding: bytes, as: UTF8.self)
            }
            names.insert(name)
        }
        return names
    }

    /// Whether optional Screen Recording permission (for reading window titles) is granted.
    static var hasWindowTitleAccess: Bool { CGPreflightScreenCaptureAccess() }
    static func requestWindowTitleAccess() { CGRequestScreenCaptureAccess() }

    // MARK: - Camera

    static func isCameraInUse() -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var dataSize: UInt32 = 0
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        guard CMIOObjectGetPropertyDataSize(system, &addr, 0, nil, &dataSize) == noErr, dataSize > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(dataSize) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &addr, 0, nil, dataSize, &used, &devices) == noErr else { return false }

        for device in devices {
            var runAddr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var running: UInt32 = 0
            var got: UInt32 = 0
            if CMIOObjectGetPropertyData(device, &runAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &running) == noErr,
               running != 0 {
                return true
            }
        }
        return false
    }

    // MARK: - Microphone

    static func isMicrophoneInUse() -> Bool {
        if #available(macOS 14.0, *) {
            return anyProcessCapturingAudioInput()
        }
        return anyInputDeviceRunning()
    }

    /// macOS 14+: ask CoreAudio which processes are actively recording.
    /// Precise – playing music on AirPods doesn't count, only real mic capture.
    @available(macOS 14.0, *)
    private static func anyProcessCapturingAudioInput() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return false }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &objects) == noErr else { return false }

        let myPID = ProcessInfo.processInfo.processIdentifier
        for obj in objects {
            var inAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningInput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var running: UInt32 = 0
            var rSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(obj, &inAddr, 0, nil, &rSize, &running) == noErr, running != 0 else { continue }

            var pidAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var pid: pid_t = 0
            var pSize = UInt32(MemoryLayout<pid_t>.size)
            if AudioObjectGetPropertyData(obj, &pidAddr, 0, nil, &pSize, &pid) == noErr, pid == myPID { continue }
            return true
        }
        return false
    }

    /// macOS 13 fallback: is any input-capable device running?
    private static func anyInputDeviceRunning() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return false }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return false }

        for id in ids {
            var sAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain)
            var sSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &sAddr, 0, nil, &sSize) == noErr, sSize > 0 else { continue }
            // Skip devices that also have output (e.g. AirPods) – they'd report "running" during music playback.
            var oAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain)
            var oSize: UInt32 = 0
            if AudioObjectGetPropertyDataSize(id, &oAddr, 0, nil, &oSize) == noErr, oSize > 0 { continue }

            var rAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var running: UInt32 = 0
            var rSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(id, &rAddr, 0, nil, &rSize, &running) == noErr, running != 0 { return true }
        }
        return false
    }
}
