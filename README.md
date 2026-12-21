# Hark

Full-screen, unmissable alerts before your calendar meetings. macOS menu bar app, no accounts, no network.

## Why this exists

Built after diagnosing a meeting-alert app that silently failed to fire. The
investigation found the app running, the Mac awake, calendar access granted, the
right calendar enabled, no Focus mode active — and still no alert, twice in a row.
It had no app-level logging, so there was no way to find out why from the outside.

Hark's design follows directly from that:

- **Alerts cannot be lost to a single timer.** Three independent mechanisms arm
  them (see below).
- **Every skip is logged with a reason**, via `os_log`, so a missed alert is
  always explainable after the fact.
- **Filters default to off.** A filter that is on by default is a filter that
  eats alerts before you know it exists.
- **Exactly one interruption by default.** Reliability is the scheduler's job,
  not something to buy with extra screen takeovers.

## Alert stages

An alert is a **stage**: a lead time plus a style. Add as many as you like.

| Style | What it does |
|---|---|
| `Menu bar` | Highlights the menu bar item in the accent colour. No interruption. |
| `Notification` | A standard banner you can ignore or dismiss. |
| `Full screen` | Covers every display until you respond. |

**The default is a single full-screen stage at 1 minute.** A takeover only works
if it's rare — fire it three times per meeting and you train yourself to swat it
away without reading it, which is exactly the reflex this kind of app exists to
defeat. The Alerts tab warns you if you configure more than one full-screen stage.

If you want earlier warnings, make them a different *kind* of event rather than
the same event repeated — say a menu-bar highlight at 10 minutes, a banner at 5,
and the takeover at 1.

A configuration written before stages existed is migrated the same way: its
nearest lead becomes full screen, anything earlier becomes a notification.

## Install

Download `Hark-x.y.z.dmg` from [Releases](https://github.com/ameliabradley/hark/releases)
and drag Hark to Applications.

**It is not notarized**, so the first launch will be refused outright with
"Apple could not verify 'Hark' is free of malware". That is Gatekeeper
reacting to the download, not to anything the app does. Clear the quarantine
flag once:

```sh
xattr -d com.apple.quarantine /Applications/Hark.app
```

Or open **System Settings → Privacy & Security**, scroll to the blocked-app
notice, and click **Open Anyway**. Since macOS 15 there is no Control-click
shortcut for this.

Notarizing properly needs a paid Apple Developer account; until then the
warning is unavoidable. Building from source avoids it entirely, since nothing
is downloaded and nothing gets quarantined.

## Build and run

Requires macOS 14+ and a Swift 6 toolchain.

```sh
Scripts/bundle.sh release
Scripts/install.sh          # to /Applications
```

That signs ad-hoc, which is what you want here — see **Signing** below.

To produce a disk image for a release:

```sh
Scripts/bundle.sh release
Scripts/dmg.sh              # writes dist/Hark-<version>.dmg
```

With Xcode present, `bundle.sh` compiles `AppIcon.icon` into `Assets.car` via
`actool`; without it, the committed `Resources/AppIcon.icns` is used instead and
the icon is flat rather than layered.

You must launch the `.app`, not `swift run`. EventKit permission prompts are
driven by `NSCalendarsFullAccessUsageDescription`, and TCC only reads that key
from a bundle's `Info.plist` — a bare binary gets denied with no explanation.

## Launch at login

**Advanced → Open Hark at login**, via `SMAppService`.

This is the most load-bearing setting in the app. Every guarantee the scheduler
makes — precise timers, heartbeat sweeps, catch-up after sleep — is conditional
on the process existing. The incident that prompted this project was not a bad
setting; it was an alerting app that wasn't running.

macOS owns the truth, not UserDefaults: the toggle reflects
`SMAppService.mainApp.status`, so revoking the login item in System Settings is
reflected here rather than silently disagreeing with it.

Two states the UI calls out explicitly:

- **Requires approval.** macOS can accept the registration but hold it pending
  your approval under System Settings → General → Login Items. That isn't an
  error, but the app won't start until you act, so the window says so and links
  straight there.
- **Running from a build folder.** A login item points at a fixed path.
  Registering one in `build/` means the next `swift build` swaps the binary
  underneath macOS, and `rm -rf build/` breaks startup silently. Install to
  `/Applications` first.

## Signing

**Use ad-hoc signing.** `Scripts/bundle.sh` does this by default.

A self-signed identity breaks calendar access, which is worse than anything it
fixes. `Scripts/make-signing-cert.sh` exists and works, but signing with its
identity leaves the app unable to get TCC permission at all:

```
tccd: ... kTCCServiceCalendar ... Auth Right: Unknown (None), DB Action:None
```

No entry, no prompt, no error the app can see — `requestFullAccessToEvents`
just returns false. `FocusStatus` is granted in the same launch, so TCC is
reaching the app fine; it is specifically refusing calendar.

The cause is the trust domain. `security add-trusted-cert` without `-d` writes
to the **user** trust domain, and `tccd` runs as root, so it never sees that
trust. From its side the signature chain is untrusted and it declines to create
a TCC entry. `codesign --verify -R='anchor trusted'` passes as your user, which
makes this look fine right up until the app can't read a calendar.

Trusting the certificate in the admin domain instead should fix it, and needs
`sudo`:

```sh
security find-certificate -c "Hark Dev" -p > /tmp/hark-dev.pem
sudo security add-trusted-cert -d -r trustRoot -p codeSign \
  -k /Library/Keychains/System.keychain /tmp/hark-dev.pem
```

That is untested here. Ad-hoc is known to work, so it is the default.

### Doesn't ad-hoc break permissions on every rebuild?

No — that assumption was wrong, and the logs disprove it. An ad-hoc signature
does change with every build, but TCC kept this app's calendar grant across
repeated rebuild-and-reinstall cycles. The only thing that ever broke it was
switching to a self-signed identity.

If permission does get wedged, reset just this app and relaunch:

```sh
tccutil reset Calendar com.ameliabradley.hark
tccutil reset Reminders com.ameliabradley.hark
```

The Advanced tab notes when the running build is ad-hoc signed. That note is
informational, not a warning to act on.

### Permissions

On first launch macOS asks for Calendar access. Grant **Full Access**, not
"Add Events Only" — write-only access lets the app enumerate calendars but not
read events, which looks identical to a working app that never fires.

Notification-style stages ask for notification permission the first time such a
stage exists, rather than on launch, so the default config never prompts.

## How alerts are scheduled

`EventScheduler` arms every alert three ways, because this is the part that must
not fail:

1. **A precise `DispatchSourceTimer`** at the next alert's exact moment, 50ms leeway.
2. **A 30-second heartbeat** that sweeps for anything overdue, so a delayed,
   coalesced, or lost timer still gets caught.
3. **Catch-up on rebuild.** An alert whose moment has passed but whose meeting
   has *not yet started* fires immediately instead of being dropped. Being told
   four minutes late is useful; being told nothing is not.

Rebuilds are triggered by `EKEventStoreChanged`, `UserDefaults` changes, system
clock changes, and `NSWorkspace.didWakeNotification` — timers don't run while the
machine is asleep, so waking re-arms everything and lets catch-up handle the gap.

## Colliding meetings

Two meetings at the same time produce two alerts at the same instant. Delivering
those one at a time means the second overlay replaces the first and a meeting
disappears without a trace — the same failure as never alerting, just harder to
notice.

`AlertSweep.partition` therefore returns *every* alert that is due, and they are
shown in one overlay: the soonest meeting leads, the rest are listed beneath it
with their own join buttons, because when meetings collide you have to pick one
and the alert should make that choice directly actionable.

The presenter merges rather than replaces, so an alert arriving while an overlay
is already up joins it. Joining one meeting removes just that one and leaves the
rest on screen.

`AlertSweep` is a pure function over an `AlertTiming` protocol — no EventKit, no
main actor, no real clock — which is what makes it testable.

## Debugging

Everything goes through `os_log` under one subsystem:

```sh
log stream --predicate 'subsystem == "com.ameliabradley.hark"' --info
```

Categories: `scheduler`, `rules`, `store`, `overlay`. Every suppressed event
logs its reason:

```
skip 'Team Standup' — declined by you
skip 'Lunch' — calendar not enabled
FIRE 'Design Review' at lead 300s
catch-up fire 'Design Review' (12s late)
```

## Layout

```
Sources/Hark/
  App/          HarkApp (entry), AppDelegate, FocusMonitor
  Calendar/     EventStore, EventScheduler, RulesEngine, MeetingServices
  Overlay/      OverlayPresenter, OverlayWindow, OverlayView, AlertEvent
  MenuBar/      StatusBarController
  Audio/        AudioEngine
  Preferences/  Preferences
  Support/      Log
Tests/HarkTests/
  WorkHoursTests
```

`RulesEngine` is pure and non-isolated: it takes an immutable `RuleSet` snapshot
rather than the main-actor `Preferences`, so it is testable without hopping actors.

## Tests

```sh
swift test
```

**Requires full Xcode**, not just Command Line Tools — `XCTest` ships with Xcode.
`swift build` works fine either way; only `swift test` needs it.

The suite covers the work-hours filter, which is the highest-risk rule in the
app: when it's wrong it suppresses silently. The key regression test asserts that
a noon meeting in Chicago (18:00 UTC) is *inside* a 9-to-5 window — comparing
against UTC instead of local wall-clock time would suppress every afternoon
meeting west of Greenwich.

## Settings

Open with **Settings…** from the menu bar item, or ⌘, while Hark is focused.
Four tabs:

- **Calendars** — per-calendar toggles grouped by account, with each calendar's
  colour. Warns inline when calendar access is missing or when nothing is
  enabled, since both of those look identical to a working app that never fires.
- **Alerts** — add, remove and edit stages (lead time + style), alert sound,
  auto-dismiss at meeting start, and a test alert button.
- **Rules** — skip declined / solo / link-less events, title blocklist, work
  hours (with local-time day and hour pickers), Focus suppression.
- **Advanced** — launch at login, and the exact `log stream` command for
  diagnostics.

Hark is an accessory app with no Dock icon, so the settings window temporarily
promotes it to a regular app to take keyboard focus, then drops back on close.

## Status

Early. Working: menu bar with next-alert countdown, settings window, per-calendar
toggles, unlimited alert stages with three styles, full-screen overlay on every
display with join/snooze/dismiss, notification banners, repeating alert sound with
system sound selection, auto-dismiss at start.

Also working: launch at login, stable code signing, install to /Applications.

### Not built yet

Roughly in the order I'd reach for them:

- **Wrap-up alerts** — fire N minutes before a meeting *ends*, not just before
  it starts.
- **Reminders** — alert on overdue Apple Reminders through the same overlay.
- **Auto-dismiss on join** — close the alert when a meeting app launches,
  rather than only at the scheduled start time. `MeetingServices` already
  carries the bundle identifiers for this; nothing reads them yet.
- **Per-calendar stages** — different lead times per calendar, so a shared
  team calendar can be quieter than your own.
- **Overlay appearance options** — currently one look (full-screen black). A
  lighter floating card, or a vibrancy/blur treatment, would suit people who
  find the takeover too stark.
- **Custom alert sounds** — only system sounds today; no way to import your own.
- **Global hotkeys** — dismiss or snooze from any app without reaching for the
  mouse. The `KeyboardShortcuts` dependency is already linked.
- **Travel padding** — extra buffer on events with a location, so you're warned
  early enough to actually walk there.
- **Variable snooze** — 5 minutes is hard-coded; 1/2/10 would be better.
- **Quiz-to-dismiss** — require answering a trivial question before dismissing,
  to defeat reflex muscle memory.
- **iCloud settings sync** — settings are per-Mac.
- **Auto-update** — no update mechanism at all; updating means rebuilding.
- **Conflict awareness** — the overlay batches simultaneous meetings but doesn't
  say they're double-booked.
