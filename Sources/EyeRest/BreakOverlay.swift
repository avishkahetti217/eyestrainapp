import AppKit
import SwiftUI

/// Borderless full-screen window that can take keyboard focus (for Esc).
final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class BreakModel: ObservableObject {
    @Published var remaining: Int
    let total: Int
    let isLong: Bool
    let message: String
    let tip: String
    let allowSkip: Bool
    let allowPostpone: Bool
    var onAction: ((BreakOverlay.Outcome) -> Void)?

    init(total: Int, isLong: Bool, message: String, tip: String, allowSkip: Bool, allowPostpone: Bool) {
        self.total = total
        self.remaining = total
        self.isLong = isLong
        self.message = message
        self.tip = tip
        self.allowSkip = allowSkip
        self.allowPostpone = allowPostpone
    }
}

/// Shows the black "REST" screen on every display.
@MainActor
final class BreakOverlay {

    enum Outcome {
        case completed
        case completedSilently          // e.g. screen got locked during the break
        case skipped
        case postponed(TimeInterval)
        case interruptedByMeeting(String)
    }

    static let shortTips = [
        "Blink slowly a few times to re-moisten your eyes.",
        "Let your focus soften on the farthest point you can see.",
        "Relax your shoulders and unclench your jaw.",
        "Take a slow, deep breath in… and out.",
        "If there's a window nearby, look outside — natural light helps.",
        "Roll your shoulders back and sit up tall.",
        "Gently close your eyes, then look far away again.",
    ]
    static let longTips = [
        "Stand up and walk around for a minute.",
        "Get a glass of water — staying hydrated helps dry eyes.",
        "Stretch your neck: tilt your ear gently toward each shoulder.",
        "Look out of a window and let your eyes wander.",
    ]

    private var windows: [NSWindow] = []
    private var model: BreakModel?
    private var timer: Timer?
    private var endDate = Date()
    private var keyMonitor: Any?
    private var previousApp: NSRunningApplication?
    private var completion: ((Outcome) -> Void)?

    var isShowing: Bool { !windows.isEmpty }

    func show(duration: Int, isLong: Bool, message: String,
              allowSkip: Bool, allowPostpone: Bool,
              completion: @escaping (Outcome) -> Void) {
        guard !isShowing else { return }
        self.completion = completion

        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front

        let tip = (isLong ? Self.longTips : Self.shortTips).randomElement() ?? ""
        let model = BreakModel(total: duration, isLong: isLong, message: message, tip: tip,
                               allowSkip: allowSkip, allowPostpone: allowPostpone)
        model.onAction = { [weak self] outcome in self?.dismiss(outcome) }
        self.model = model
        endDate = Date().addingTimeInterval(TimeInterval(duration))

        let mainScreen = NSScreen.main ?? NSScreen.screens.first
        for screen in NSScreen.screens {
            let w = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            w.setFrame(screen.frame, display: false)
            w.level = .screenSaver
            w.backgroundColor = .black
            w.isOpaque = true
            w.hasShadow = false
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.contentView = NSHostingView(rootView: BreakView(model: model, showControls: screen == mainScreen))
            w.alphaValue = 0
            w.orderFrontRegardless()
            windows.append(w)
            if screen == mainScreen { w.makeKey() }
        }

        NSApp.activate(ignoringOtherApps: true)
        windows.first { $0.screen == mainScreen }?.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.8
            windows.forEach { $0.animator().alphaValue = 1 }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, model.allowSkip { self?.dismiss(.skipped) }   // Esc
            return nil   // swallow all keystrokes during the break
        }

        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func update() {
        guard let model else { return }
        let left = max(0, Int(endDate.timeIntervalSinceNow.rounded(.up)))
        if left != model.remaining { model.remaining = left }
        if left == 0 { dismiss(.completed) }
    }

    func dismiss(_ outcome: Outcome) {
        guard isShowing else { return }
        timer?.invalidate(); timer = nil
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }

        let closing = windows
        windows = []
        model = nil
        let done = completion
        completion = nil

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.5
            closing.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: {
            closing.forEach { $0.orderOut(nil) }
        })

        previousApp?.activate()
        previousApp = nil
        done?(outcome)
    }
}

// MARK: - SwiftUI break screen

struct BreakView: View {
    @ObservedObject var model: BreakModel
    let showControls: Bool

    private var progress: Double {
        model.total == 0 ? 0 : Double(model.total - model.remaining) / Double(model.total)
    }

    private var timeText: String {
        model.remaining >= 60
            ? String(format: "%d:%02d", model.remaining / 60, model.remaining % 60)
            : "\(model.remaining)"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                Image(systemName: model.isLong ? "figure.walk" : "eye")
                    .font(.system(size: 42, weight: .ultraLight))
                    .foregroundColor(.white.opacity(0.55))

                Text(model.isLong ? "TAKE A BREAK" : "REST")
                    .font(.system(size: 78, weight: .ultraLight))
                    .tracking(18)
                    .foregroundColor(.white)
                    .padding(.top, 22)

                Text(model.message)
                    .font(.system(size: 24, weight: .light))
                    .foregroundColor(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)

                ZStack {
                    Circle().stroke(Color.white.opacity(0.10), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Color.white.opacity(0.8), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: progress)
                    Text(timeText)
                        .font(.system(size: 46, weight: .ultraLight).monospacedDigit())
                        .foregroundColor(.white.opacity(0.9))
                }
                .frame(width: 150, height: 150)
                .padding(.top, 48)

                Text(model.tip)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundColor(.white.opacity(0.42))
                    .padding(.top, 40)

                Spacer()

                if showControls && (model.allowPostpone || model.allowSkip) {
                    HStack(spacing: 14) {
                        if model.allowPostpone {
                            OverlayButton(title: "Postpone 1 min") { model.onAction?(.postponed(60)) }
                            OverlayButton(title: "Postpone 5 min") { model.onAction?(.postponed(300)) }
                        }
                        if model.allowSkip {
                            OverlayButton(title: "Skip  ·  esc") { model.onAction?(.skipped) }
                        }
                    }
                    .padding(.bottom, 60)
                } else {
                    Color.clear.frame(height: 90)
                }
            }
            .padding(40)
        }
    }
}

private struct OverlayButton: View {
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(hover ? 0.95 : 0.55))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(
                    Capsule().fill(Color.white.opacity(hover ? 0.14 : 0.06))
                )
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
