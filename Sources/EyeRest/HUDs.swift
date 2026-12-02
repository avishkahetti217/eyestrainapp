import AppKit
import SwiftUI

/// A floating, non-activating panel (doesn't steal focus from what you're typing in).
final class HUDPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { true }

    func placeTopRight(margin: CGFloat = 14) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let vf = screen?.visibleFrame else { return }
        setFrameOrigin(NSPoint(x: vf.maxX - frame.width - margin, y: vf.maxY - frame.height - margin))
    }

    func placeTopCenter(margin: CGFloat = 40) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let vf = screen?.visibleFrame else { return }
        setFrameOrigin(NSPoint(x: vf.midX - frame.width / 2, y: vf.maxY - frame.height - margin))
    }

    func fade(in show: Bool, duration: TimeInterval = 0.3) {
        if show {
            alphaValue = 0
            orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            animator().alphaValue = show ? 1 : 0
        }, completionHandler: { [weak self] in
            if !show { self?.orderOut(nil) }
        })
    }
}

// MARK: - Heads-up before a break

@MainActor
final class WarningHUD {
    private weak var controller: BreakController?
    private var panel: HUDPanel?

    init(controller: BreakController) { self.controller = controller }

    func show() {
        guard let controller, panel == nil else { return }
        let p = HUDPanel(size: NSSize(width: 330, height: 104))
        p.contentView = NSHostingView(rootView: WarningView(controller: controller))
        p.placeTopRight()
        panel = p
        p.fade(in: true)
    }

    func hide() {
        guard let p = panel else { return }
        panel = nil
        p.fade(in: false)
    }
}

private struct WarningView: View {
    @ObservedObject var controller: BreakController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "eye")
                    .font(.system(size: 20, weight: .light))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Eye break in \(controller.secondsUntilBreak)s")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    Text("Get ready to look away from the screen")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 8) {
                Button("Start now") { controller.takeBreakNow() }
                    .keyboardShortcut(.defaultAction)
                if Prefs.allowPostpone {
                    Button("+5 min") { controller.postpone(by: 300) }
                }
                if Prefs.allowSkip {
                    Button("Skip") { controller.skipNextBreak() }
                }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 330, height: 104)
        .background(VisualEffect().clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.1)))
    }
}

// MARK: - Blink reminder

@MainActor
final class BlinkHUD {
    private var panel: HUDPanel?

    func flash() {
        guard panel == nil else { return }
        let p = HUDPanel(size: NSSize(width: 170, height: 48))
        p.ignoresMouseEvents = true
        p.contentView = NSHostingView(rootView:
            HStack(spacing: 8) {
                Image(systemName: "eye").font(.system(size: 16, weight: .light))
                Text("Blink").font(.system(size: 15, weight: .medium))
            }
            .frame(width: 170, height: 48)
            .background(VisualEffect().clipShape(Capsule()))
        )
        p.placeTopCenter()
        panel = p
        p.fade(in: true, duration: 0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            MainActor.assumeIsolated {
                self?.panel?.fade(in: false, duration: 0.8)
                self?.panel = nil
            }
        }
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
