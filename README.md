# EyeRest

A small macOS menu bar app that protects your eyes with the **20-20-20 rule**: every
20 minutes, the screen goes black with a **REST** message telling you to look at
something about 20 feet (6 m) away for 20 seconds.

It **never pops up during Google Meet, Zoom, or other calls**.

## Install

```bash
./scripts/build.sh --install     # builds, copies to /Applications (or ~/Applications), launches
```

Requires macOS 13+ and the Xcode command line tools. EyeRest lives in the menu bar
(eye icon + countdown) and has no Dock icon.

## Features

| Feature | Details |
|---|---|
| Break screen | Full-screen black screen on **every display** with "REST", your message, a countdown ring and an eye-care tip. Fades in and out. |
| Standard timing | 20 min between breaks, 20 s break. Both adjustable, with a one-click "recommended" reset. |
| Long breaks | Optional, e.g. a 5-min "stand up & stretch" break every 3rd break. |
| Meeting detection | Holds breaks while: Zoom is in a meeting, a Google Meet / Zoom meeting window is open, **any app uses the camera**, or **any app uses the microphone**. A held break starts 1 min after the meeting ends. If a call starts *during* a break, the break screen closes immediately. |
| Excluded apps | Hold breaks while chosen apps are in front (e.g. Keynote, PowerPoint). |
| Heads-up | A small panel N seconds before a break with **Start now / +5 min / Skip**. It doesn't steal keyboard focus. |
| Skip / postpone | On the break screen: Postpone 1 min, Postpone 5 min, Skip (Esc). |
| Strict mode | Turn off skip and postpone so breaks can't be dismissed. |
| Pause | 15 min, 30 min, 1 h, 2 h, until tomorrow, or until you resume. |
| Natural breaks | The timer resets if you're idle for 5 min (configurable), or after the screen is locked or asleep for at least a break's length. |
| Blink reminders | Optional small "Blink" toast every N minutes. |
| Sound | Optional chime when a break ends (choice of system sounds). |
| Statistics | Breaks taken, skipped, postponed and held for meetings: today and the last 7 days. |
| Launch at login | One toggle in Settings → General. |

## Meeting detection notes

* Camera and microphone detection need **no permissions**. They cover Google Meet,
  Zoom, Teams, FaceTime, Slack huddles, Webex and so on.
* Detecting Google Meet by window title is optional. It needs Screen Recording
  permission (Settings → Meetings → Grant…), because macOS hides other apps'
  window titles otherwise.
* Check what EyeRest currently sees:
  `~/Applications/EyeRest.app/Contents/MacOS/EyeRest --check-meeting` (or `/Applications/...`)

## Project layout

```
Sources/EyeRest/
  main.swift             entry point (+ --check-meeting diagnostic)
  AppDelegate.swift      menu bar icon, menu, settings window
  BreakController.swift  timer engine: idle/lock handling, meeting hold, long breaks
  BreakOverlay.swift     the black full-screen REST screen
  HUDs.swift             heads-up panel and blink reminder
  MeetingDetector.swift  Zoom/Meet/camera/microphone detection
  SettingsView.swift     SwiftUI settings (Breaks, Break Screen, Meetings, General, Stats)
  Prefs.swift, Stats.swift
scripts/build.sh         builds build/EyeRest.app (--install to copy to /Applications)
```
