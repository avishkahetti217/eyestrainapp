import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = BreakController()
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var lastStatusTitle = ""
    private var lastStatusSymbol = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Only one instance at a time.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id)
               .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApp.terminate(nil)
            return
        }

        Prefs.registerDefaults()
        installMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        controller.onChange = { [weak self] in self?.refreshStatusItem() }
        controller.start()
        refreshStatusItem()

        if !UserDefaults.standard.bool(forKey: Key.hasLaunchedBefore) {
            UserDefaults.standard.set(true, forKey: Key.hasLaunchedBefore)
            openSettings()
        }
    }

    // MARK: - Status item

    private func format(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func refreshStatusItem() {
        guard let button = statusItem?.button else { return }
        var symbol = "eye"
        var title = ""
        switch controller.phase {
        case .working:
            title = format(controller.secondsUntilBreak)
        case .waitingForMeeting:
            symbol = "video"
            title = "Meeting"
        case .onBreak:
            symbol = "eye.fill"
            title = "Rest"
        case .paused:
            symbol = "eye.slash"
            title = "Paused"
        }
        if !Prefs.showTimerInMenuBar { title = "" }
        let display = title.isEmpty ? "" : " \(title)"
        if symbol != lastStatusSymbol {
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "EyeRest")
            img?.isTemplate = true
            button.image = img
            lastStatusSymbol = symbol
        }
        if display != lastStatusTitle {
            button.title = display
            lastStatusTitle = display
        }
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let header: String
        switch controller.phase {
        case .working:
            header = "Next break in \(format(controller.secondsUntilBreak))"
        case .waitingForMeeting(let reason):
            header = "Break on hold — \(reason)"
        case .onBreak:
            header = "Taking a break…"
        case .paused:
            if let until = controller.pausedUntil, until != .distantFuture {
                header = "Paused until \(until.formatted(date: .omitted, time: .shortened))"
            } else {
                header = "Paused"
            }
        }
        menu.addItem(disabled(header))
        menu.addItem(.separator())

        menu.addItem(item("Take a Break Now", #selector(takeBreak), key: "b"))
        if controller.phase != .paused {
            menu.addItem(item("Postpone 5 Minutes", #selector(postpone5)))
            menu.addItem(item("Skip Next Break", #selector(skipNext)))
            menu.addItem(item("Restart Timer", #selector(resetTimer)))
        }
        menu.addItem(.separator())

        if controller.isPaused {
            menu.addItem(item("Resume", #selector(resume), key: "r"))
        } else {
            let pauseItem = NSMenuItem(title: "Pause", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (title, minutes) in [("For 15 Minutes", 15), ("For 30 Minutes", 30), ("For 1 Hour", 60), ("For 2 Hours", 120)] {
                let i = item(title, #selector(pauseFor(_:)))
                i.tag = minutes
                sub.addItem(i)
            }
            sub.addItem(item("Until Tomorrow", #selector(pauseTomorrow)))
            sub.addItem(item("Until I Resume", #selector(pauseIndefinitely)))
            pauseItem.submenu = sub
            menu.addItem(pauseItem)
        }
        menu.addItem(.separator())

        let t = Stats.today()
        menu.addItem(disabled("Today: \(t[.completed] ?? 0) breaks taken · \(t[.skipped] ?? 0) skipped"))
        menu.addItem(.separator())
        let countdown = item("Show Countdown in Menu Bar", #selector(toggleCountdown))
        countdown.state = Prefs.showTimerInMenuBar ? .on : .off
        menu.addItem(countdown)
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(item("About EyeRest", #selector(about)))
        menu.addItem(item("Quit EyeRest", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    @objc private func takeBreak() { controller.takeBreakNow() }
    @objc private func postpone5() { controller.postpone(by: 300) }
    @objc private func skipNext() { controller.skipNextBreak() }
    @objc private func resetTimer() { controller.resetTimer() }
    @objc private func resume() { controller.resume() }
    @objc private func pauseFor(_ sender: NSMenuItem) { controller.pause(for: TimeInterval(sender.tag * 60)) }
    @objc private func pauseTomorrow() { controller.pauseUntilTomorrow() }
    @objc private func pauseIndefinitely() { controller.pause(for: nil) }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func toggleCountdown() {
        UserDefaults.standard.set(!Prefs.showTimerInMenuBar, forKey: Key.showTimerInMenuBar)
        refreshStatusItem()
    }

    @objc private func about() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: "Rest your eyes with the 20-20-20 rule.\nEvery 20 minutes, look 20 feet away for 20 seconds."),
        ])
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
                             styleMask: [.titled, .closable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "EyeRest Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(controller: controller))
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Accessory apps have no visible menu bar, but a main menu makes ⌘W, ⌘C/⌘V etc. work in Settings.
    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit EyeRest", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = window
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }
}
