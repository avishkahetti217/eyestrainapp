import SwiftUI
import AppKit
import ServiceManagement
import UniformTypeIdentifiers

struct SettingsView: View {
    let controller: BreakController

    var body: some View {
        TabView {
            BreaksTab(controller: controller)
                .tabItem { Label("Breaks", systemImage: "timer") }
            BreakScreenTab(controller: controller)
                .tabItem { Label("Break Screen", systemImage: "display") }
            MeetingsTab(controller: controller)
                .tabItem { Label("Meetings", systemImage: "video") }
            GeneralTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            StatsTab()
                .tabItem { Label("Stats", systemImage: "chart.bar") }
        }
        .frame(width: 560, height: 520)
    }
}

// MARK: - Breaks

private struct BreaksTab: View {
    let controller: BreakController
    @AppStorage(Key.workMinutes) private var workMinutes = 20
    @AppStorage(Key.breakSeconds) private var breakSeconds = 20
    @AppStorage(Key.longBreakEnabled) private var longEnabled = false
    @AppStorage(Key.longBreakEvery) private var longEvery = 3
    @AppStorage(Key.longBreakMinutes) private var longMinutes = 5

    var body: some View {
        Form {
            Section {
                Stepper(value: $workMinutes, in: 1...120) {
                    LabeledContent("Remind me every", value: "\(workMinutes) min")
                }
                Stepper(value: $breakSeconds, in: 5...300, step: 5) {
                    LabeledContent("Break length", value: "\(breakSeconds) sec")
                }
                Button("Use recommended 20-20-20 rule") {
                    workMinutes = 20; breakSeconds = 20
                }
            } header: {
                Text("Eye breaks")
            } footer: {
                Text("20-20-20 rule: every 20 minutes, look at something 20 feet (6 m) away for 20 seconds.")
                    .foregroundColor(.secondary)
            }

            Section("Long breaks") {
                Toggle("Enable long breaks", isOn: $longEnabled)
                Stepper(value: $longEvery, in: 2...8) {
                    LabeledContent("Every", value: "\(longEvery) breaks (~\(longEvery * workMinutes) min)")
                }
                .disabled(!longEnabled)
                Stepper(value: $longMinutes, in: 1...30) {
                    LabeledContent("Long break length", value: "\(longMinutes) min")
                }
                .disabled(!longEnabled)
            }
        }
        .formStyle(.grouped)
        .onChange(of: workMinutes) { _ in controller.resetTimer() }
    }
}

// MARK: - Break screen

private struct BreakScreenTab: View {
    let controller: BreakController
    @AppStorage(Key.message) private var message = Defaults.message
    @AppStorage(Key.allowSkip) private var allowSkip = true
    @AppStorage(Key.allowPostpone) private var allowPostpone = true
    @AppStorage(Key.warningEnabled) private var warningEnabled = true
    @AppStorage(Key.warningSeconds) private var warningSeconds = 10
    @AppStorage(Key.playSound) private var playSound = true
    @AppStorage(Key.soundName) private var soundName = "Glass"

    private let sounds = ["Glass", "Tink", "Purr", "Pop", "Hero", "Ping", "Submarine", "Blow", "Bottle", "Frog", "Funk", "Morse", "Sosumi", "Basso"]

    var body: some View {
        Form {
            Section("Message") {
                TextField("Message", text: $message, axis: .vertical)
                    .lineLimit(2...3)
                Button("Reset to default") { message = Defaults.message }
            }
            Section {
                Toggle("Allow skipping a break (Esc)", isOn: $allowSkip)
                Toggle("Allow postponing a break", isOn: $allowPostpone)
            } header: {
                Text("Controls")
            } footer: {
                Text("Turn both off for strict mode: the break can't be dismissed early.")
                    .foregroundColor(.secondary)
            }
            Section("Notifications") {
                Toggle("Show a heads-up before each break", isOn: $warningEnabled)
                Stepper(value: $warningSeconds, in: 3...60) {
                    LabeledContent("Heads-up time", value: "\(warningSeconds) sec before")
                }
                .disabled(!warningEnabled)
                Toggle("Play a sound when the break ends", isOn: $playSound)
                HStack {
                    Picker("Sound", selection: $soundName) {
                        ForEach(sounds, id: \.self) { Text($0) }
                    }
                    Button("Play") { NSSound(named: NSSound.Name(soundName))?.play() }
                }
                .disabled(!playSound)
            }
            Section {
                Button("Preview break screen now") { controller.takeBreakNow() }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Meetings

private struct MeetingsTab: View {
    let controller: BreakController
    @AppStorage(Key.detectMeetingApps) private var detectApps = true
    @AppStorage(Key.detectCamera) private var detectCamera = true
    @AppStorage(Key.detectMicrophone) private var detectMic = true
    @AppStorage(Key.excludedApps) private var excludedRaw = ""
    @State private var selection: String?
    @State private var status: String?
    @State private var hasTitleAccess = MeetingDetector.hasWindowTitleAccess

    private let refresh = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private var excluded: [String] { excludedRaw.split(separator: "\n").map(String.init) }

    var body: some View {
        Form {
            Section {
                HStack {
                    Image(systemName: status == nil ? "checkmark.circle" : "video.fill")
                        .foregroundColor(status == nil ? .green : .orange)
                    Text(status.map { "Meeting detected — \($0). Breaks are on hold." } ?? "No meeting detected right now.")
                }
            } header: {
                Text("Status")
            } footer: {
                Text("Breaks never pop up during a meeting. A due break waits until the meeting ends, then starts a minute later. If a call starts during a break, the break screen closes immediately.")
                    .foregroundColor(.secondary)
            }

            Section("Detect meetings using") {
                Toggle("Zoom & Google Meet (meeting windows/processes)", isOn: $detectApps)
                Toggle("Camera in use (Meet, Zoom, Teams, FaceTime, Slack…)", isOn: $detectCamera)
                Toggle("Microphone in use (calls with camera off)", isOn: $detectMic)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Google Meet window detection")
                        Text(hasTitleAccess ? "Enabled" : "Optional: needs Screen Recording permission to read browser tab titles. Camera/mic detection already covers most Meet calls.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    if !hasTitleAccess {
                        Button("Grant…") {
                            MeetingDetector.requestWindowTitleAccess()
                            hasTitleAccess = MeetingDetector.hasWindowTitleAccess
                        }
                    }
                }
            }

            Section {
                List(selection: $selection) {
                    ForEach(excluded, id: \.self) { id in
                        Text(appName(for: id)).tag(id)
                    }
                }
                .frame(minHeight: 70)
                HStack {
                    Button("Add App…", action: addApp)
                    Button("Remove") {
                        guard let s = selection else { return }
                        excludedRaw = excluded.filter { $0 != s }.joined(separator: "\n")
                        selection = nil
                    }
                    .disabled(selection == nil)
                }
            } header: {
                Text("Also hold breaks while these apps are in front")
            } footer: {
                Text("e.g. Keynote or PowerPoint while presenting.").foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { status = controller.currentMeetingStatus() }
        .onReceive(refresh) { _ in
            status = controller.currentMeetingStatus()
            hasTitleAccess = MeetingDetector.hasWindowTitleAccess
        }
    }

    private func appName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var list = excluded
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !list.contains(id) { list.append(id) }
        }
        excludedRaw = list.joined(separator: "\n")
    }
}

// MARK: - General

private struct GeneralTab: View {
    @AppStorage(Key.showTimerInMenuBar) private var showTimer = true
    @AppStorage(Key.idleResetMinutes) private var idleReset = 5
    @AppStorage(Key.blinkEnabled) private var blinkEnabled = false
    @AppStorage(Key.blinkMinutes) private var blinkMinutes = 10
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch EyeRest at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = "Couldn't change login item: \(error.localizedDescription). Move EyeRest to /Applications and try again."
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError { Text(loginError).font(.caption).foregroundColor(.red) }
            }
            Section("Menu bar") {
                Toggle("Show countdown next to the menu bar icon", isOn: $showTimer)
            }
            Section {
                Picker("When I'm away from the computer for", selection: $idleReset) {
                    Text("Never reset").tag(0)
                    ForEach([1, 2, 3, 5, 10, 15], id: \.self) { Text("\($0) min").tag($0) }
                }
            } header: {
                Text("Natural breaks")
            } footer: {
                Text("If there's no keyboard/mouse activity for this long, or the screen is locked/asleep, the timer restarts — you've already rested.")
                    .foregroundColor(.secondary)
            }
            Section("Blink reminders") {
                Toggle("Show a small \"Blink\" reminder", isOn: $blinkEnabled)
                Stepper(value: $blinkMinutes, in: 1...60) {
                    LabeledContent("Every", value: "\(blinkMinutes) min")
                }
                .disabled(!blinkEnabled)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Stats

private struct StatsTab: View {
    @State private var days = Stats.lastDays(7)

    private func rate(_ c: [StatKind: Int]) -> String {
        let done = c[.completed] ?? 0, skipped = c[.skipped] ?? 0
        guard done + skipped > 0 else { return "—" }
        return "\(Int((Double(done) / Double(done + skipped) * 100).rounded()))%"
    }

    var body: some View {
        let today = days.first?.counts ?? [:]
        Form {
            Section("Today") {
                HStack(spacing: 0) {
                    StatTile(value: "\(today[.completed] ?? 0)", label: "Breaks taken")
                    StatTile(value: "\(today[.skipped] ?? 0)", label: "Skipped")
                    StatTile(value: "\(today[.postponed] ?? 0)", label: "Postponed")
                    StatTile(value: "\(today[.deferred] ?? 0)", label: "Held for meetings")
                }
            }
            Section("Last 7 days") {
                ForEach(days, id: \.date) { day in
                    HStack {
                        Text(day.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                            .frame(width: 110, alignment: .leading)
                        Text("\(day.counts[.completed] ?? 0) taken").frame(width: 70, alignment: .leading)
                        Text("\(day.counts[.skipped] ?? 0) skipped").foregroundColor(.secondary).frame(width: 80, alignment: .leading)
                        Spacer()
                        Text(rate(day.counts)).monospacedDigit()
                    }
                }
            }
            Section {
                Button("Reset statistics") { Stats.reset(); days = Stats.lastDays(7) }
            }
        }
        .formStyle(.grouped)
        .onAppear { days = Stats.lastDays(7) }
    }
}

private struct StatTile: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 28, weight: .light).monospacedDigit())
            Text(label).font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
