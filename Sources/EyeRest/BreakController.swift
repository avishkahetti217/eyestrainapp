import AppKit
import CoreGraphics

/// The scheduling engine: counts active screen time, shows the heads-up,
/// launches break screens, and defers breaks while a meeting is in progress.
@MainActor
final class BreakController: ObservableObject {

    enum Phase: Equatable {
        case working
        case waitingForMeeting(String)
        case onBreak
        case paused
    }

    @Published private(set) var phase: Phase = .working
    @Published private(set) var secondsUntilBreak: Int = 0
    @Published private(set) var pausedUntil: Date?

    /// Called once per second (and after any state change) so the menu bar can refresh.
    var onChange: (() -> Void)?

    /// After a meeting ends, wait this long before the break (with the usual heads-up).
    static let postMeetingGrace: TimeInterval = 60

    private let detector = MeetingDetector()
    private let overlay = BreakOverlay()
    private lazy var warningHUD = WarningHUD(controller: self)
    private let blinkHUD = BlinkHUD()

    private var workedSeconds: TimeInterval = 0
    private var lastTick = Date()
    private var breaksSinceLong = 0
    private var warningShown = false
    private var unavailableSince: Date?   // screen locked / asleep
    private var screenLocked = false
    private var sinceBlink: TimeInterval = 0
    private var timer: Timer?
    private var meetingCache: (at: Date, reason: String?) = (.distantPast, nil)

    var interval: TimeInterval { TimeInterval(Prefs.workMinutes * 60) }

    var isPaused: Bool { pausedUntil != nil }

    // MARK: - Lifecycle

    func start() {
        secondsUntilBreak = Int(interval)
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)   // keep ticking while menus are open
        timer = t
        observeSystemEvents()
    }

    private func observeSystemEvents() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenLocked = true; self?.becameUnavailable() }
        }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenLocked = false; self?.becameAvailable() }
        }
        let wnc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            wnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.becameUnavailable() }
            }
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            wnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.screenLocked else { return }
                    self.becameAvailable()
                }
            }
        }
    }

    private func becameUnavailable() {
        if unavailableSince == nil { unavailableSince = Date() }
        warningHUD.hide()
        if phase == .onBreak { overlay.dismiss(.completedSilently) }
    }

    private func becameAvailable() {
        guard let since = unavailableSince else { return }
        unavailableSince = nil
        lastTick = Date()
        // Being away from the screen at least as long as a break counts as one.
        if Date().timeIntervalSince(since) >= TimeInterval(Prefs.breakSeconds) {
            naturalBreak()
        }
        onChange?()
    }

    // MARK: - Tick

    private func tick() {
        let now = Date()
        let dt = max(0, min(now.timeIntervalSince(lastTick), 2))
        lastTick = now
        defer { onChange?() }

        if phase == .onBreak {
            // A call started mid-break (e.g. someone joined you to a Meet) → get out of the way.
            if let reason = meetingReason() {
                overlay.dismiss(.interruptedByMeeting(reason))
            }
            return
        }

        if let until = pausedUntil {
            if now < until { phase = .paused; return }
            resume()
        }

        if unavailableSince != nil { return }

        // Idle (no keyboard/mouse) long enough → user already took a natural break.
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                           eventType: CGEventType(rawValue: ~0)!)
        if Prefs.idleResetMinutes > 0, idle >= TimeInterval(Prefs.idleResetMinutes * 60) {
            if workedSeconds > 0 { naturalBreak() }
            return
        }

        if case .waitingForMeeting = phase {
            if let reason = meetingReason() {
                phase = .waitingForMeeting(reason)
                return
            }
            // Meeting finished: break in a minute, with the normal heads-up first.
            phase = .working
            workedSeconds = max(0, interval - Self.postMeetingGrace)
            warningShown = false
        }

        workedSeconds += dt
        let remaining = interval - workedSeconds
        secondsUntilBreak = max(0, Int(remaining.rounded(.up)))

        // Blink reminder
        if Prefs.blinkEnabled {
            sinceBlink += dt
            if sinceBlink >= TimeInterval(Prefs.blinkMinutes * 60) {
                sinceBlink = 0
                if remaining > 60, meetingReason() == nil { blinkHUD.flash() }
            }
        }

        // Heads-up before the break
        if Prefs.warningEnabled, !warningShown, remaining > 0, remaining <= TimeInterval(Prefs.warningSeconds) {
            warningShown = true
            if meetingReason() == nil { warningHUD.show() }
        }

        if remaining <= 0 {
            if let reason = meetingReason(maxAge: 0) {
                warningHUD.hide()
                phase = .waitingForMeeting(reason)
                Stats.record(.deferred)
                return
            }
            startBreak()
        }
    }

    private func meetingReason(maxAge: TimeInterval = 3) -> String? {
        if Date().timeIntervalSince(meetingCache.at) < maxAge { return meetingCache.reason }
        let reason = detector.detect()
        meetingCache = (Date(), reason)
        return reason
    }

    /// Live status for the Settings window.
    func currentMeetingStatus() -> String? { meetingReason(maxAge: 1) }

    // MARK: - Breaks

    private func startBreak() {
        warningHUD.hide()
        let isLong = Prefs.longBreakEnabled && breaksSinceLong + 1 >= Prefs.longBreakEvery
        let duration = isLong ? Prefs.longBreakMinutes * 60 : Prefs.breakSeconds
        phase = .onBreak
        secondsUntilBreak = 0
        overlay.show(duration: duration,
                     isLong: isLong,
                     message: isLong ? "Stand up, stretch, and rest your eyes away from the screen" : Prefs.message,
                     allowSkip: Prefs.allowSkip,
                     allowPostpone: Prefs.allowPostpone) { [weak self] outcome in
            self?.breakFinished(outcome, wasLong: isLong)
        }
    }

    private func breakFinished(_ outcome: BreakOverlay.Outcome, wasLong: Bool) {
        warningShown = false
        lastTick = Date()
        phase = .working
        switch outcome {
        case .completed, .completedSilently:
            Stats.record(.completed)
            breaksSinceLong = wasLong ? 0 : breaksSinceLong + 1
            workedSeconds = 0
            if case .completed = outcome, Prefs.playSound {
                NSSound(named: NSSound.Name(Prefs.soundName))?.play()
            }
        case .skipped:
            Stats.record(.skipped)
            workedSeconds = 0
        case .postponed(let seconds):
            Stats.record(.postponed)
            workedSeconds = max(0, interval - seconds)
        case .interruptedByMeeting(let reason):
            phase = .waitingForMeeting(reason)
        }
        secondsUntilBreak = max(0, Int(interval - workedSeconds))
        onChange?()
    }

    private func naturalBreak() {
        workedSeconds = 0
        sinceBlink = 0
        warningShown = false
        warningHUD.hide()
        if case .waitingForMeeting = phase { phase = .working }
        secondsUntilBreak = Int(interval)
    }

    // MARK: - User actions

    func takeBreakNow() {
        guard phase != .onBreak else { return }
        pausedUntil = nil
        startBreak()
        onChange?()
    }

    func skipNextBreak() {
        Stats.record(.skipped)
        resetTimer()
    }

    func postpone(by seconds: TimeInterval) {
        Stats.record(.postponed)
        workedSeconds = max(0, interval - seconds)
        warningShown = false
        warningHUD.hide()
        if case .waitingForMeeting = phase { phase = .working }
        secondsUntilBreak = Int(interval - workedSeconds)
        onChange?()
    }

    func resetTimer() {
        naturalBreak()
        if phase != .onBreak && pausedUntil == nil { phase = .working }
        onChange?()
    }

    func pause(for seconds: TimeInterval?) {
        if phase == .onBreak { overlay.dismiss(.skipped) }
        pausedUntil = seconds.map { Date().addingTimeInterval($0) } ?? .distantFuture
        warningHUD.hide()
        phase = .paused
        onChange?()
    }

    func pauseUntilTomorrow() {
        let cal = Calendar.current
        let tomorrow = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: Date())!)
        pause(for: tomorrow.timeIntervalSinceNow)
    }

    func resume() {
        pausedUntil = nil
        phase = .working
        naturalBreak()
        lastTick = Date()
        onChange?()
    }
}
