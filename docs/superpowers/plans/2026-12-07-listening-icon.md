# Listening steam icon Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show steam above the menu bar cup while automatic listening is on, ignore `teashot://` URLs that launch TeaShot, and stop promising that release and stop always work.

**Architecture:** `CupGlyph` gains a `listening` flag that strokes two wisps; `StatusItemController` passes the setting and extends the VoiceOver label. `AppDelegate` drops URLs delivered before `applicationDidFinishLaunching`. One Settings string changes.

**Tech Stack:** Swift, AppKit, SwiftUI, Swift Testing, `Localizable.xcstrings`.

**Spec:** `docs/superpowers/specs/2026-12-07-listening-icon-design.md`

## Global Constraints

- The glyph stays an 18 × 18 pt template image.
- Wisps: `M6.4 3.2 C5.5 2.4 7.3 1.4 6.4 0.4` and `M9.6 3.2 C8.7 2.4 10.5 1.4 9.6 0.4`, flipped coordinates, line width 1.1, round caps.
- Every new string in English (source), French, Italian, Spanish; the catalog round-trips through `json.dumps(d, ensure_ascii=False, indent=2, separators=(',', ' : '), sort_keys=True) + '\n'`.
- Measured on 2026-12-07 (spike build): a URL that launches TeaShot arrives after `applicationWillFinishLaunching` and before `applicationDidFinishLaunching`.
- No commit: the human has not asked for one.

## Review Focus

- Listening toggled while the menu is closed: the icon updates at once (observation reads `settings.listensForLeases` inside `updateButton`).
- Timer running with listening on: the tea level and the steam both show; the steam never overlaps the cup rim at y = 4.
- `teashot on` while TeaShot is not running: the launch ignores it; a second `teashot on` starts the session. Documented.
- A URL sent while TeaShot runs keeps working (only launch-time URLs are dropped).

---

### Task 1: Steam glyph and VoiceOver label

**Files:**
- Modify: `TeaShot/MenuBar/CupGlyph.swift`, `TeaShot/MenuBar/StatusItemController.swift:28-33`, `TeaShot/Localizable.xcstrings`
- Test: `TeaShotTests/PresentationTests.swift`

**Interfaces:**
- Produces: `CupGlyph.image(level: Double, listening: Bool = false) -> NSImage`

- [ ] **Step 1: Write the failing tests** `steamShowsOnlyWhileListening`: render `image(level: 0, listening: true)` and `image(level: 0, listening: false)` into an 18 × 18 bitmap; expect an opaque pixel in rows y < 4 (flipped) for the first, none for the second.
- [ ] **Step 2: Run** `make test`; expect a compile failure on `listening:`.
- [ ] **Step 3: Implement** the flag in `CupGlyph`; in `updateButton` pass `model.settings.listensForLeases` and append `localization("automatic listening on")` to the accessibility label, joined with ", ". Add the string: fr "écoute automatique activée", it "ascolto automatico attivo", es "escucha automática activada".
- [ ] **Step 4: Run** `make lint && make test`; expect all pass.

### Task 2: Ignore URLs that launch TeaShot

**Files:**
- Modify: `TeaShot/App/AppDelegate.swift`, `docs/automation.md`, `SECURITY.md`

- [ ] **Step 1: Implement** `private var isLaunched = false`, set to `true` at the end of `applicationDidFinishLaunching`; in `application(_:open:)`, while `!isLaunched`, log `Ignored URLs that launched TeaShot` with `urlLog` and return. Reason: a browser that launches TeaShot may not be identifiable.
- [ ] **Step 2: Document** in `docs/automation.md` (Transport) that a URL that launches TeaShot does nothing, so `teashot on` must run again once TeaShot is up; one line in `SECURITY.md`.
- [ ] **Step 3: Verify by hand** (no unit seam in `AppDelegate`): quit TeaShot, `open -g -a <Debug TeaShot.app> "teashot://hold?id=cold-x&ttl=10"`; the log shows the ignore line and no lease appears; a second `open` while running holds.

### Task 3: Listening subtitle

**Files:**
- Modify: `TeaShot/Settings/AutomationSettings.swift:30`, `TeaShot/Localizable.xcstrings`

- [ ] **Step 1: Replace** the key `While it is off, requests to keep the Mac awake are refused. Release and stop always work.` with `While it is off, requests to keep the Mac awake are refused.`; translate by dropping the second sentence of each existing translation; remove the old key.
- [ ] **Step 2: Run** `make lint && make test`; expect all pass.
