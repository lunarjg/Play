import AppKit
import ApplicationServices
import EventKit
import Darwin
import SwiftUI

@MainActor extension DesktopApp {
  func runCheck() {
    Task { @MainActor in
      let results = await self.runClickCheck()
      self.runWindowChecks(results)
    }
  }

  private func pause(_ seconds: Double) async {
    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
  }

  private func windowState() -> String {
    "pinned=\(isPinned) pass=\(UserDefaults.standard.bool(forKey: "pass"))"
      + " level=\(window.level.rawValue)"
      + " shadow=\(window.hasShadow) sheet=\(nav.sheet?.id ?? "nil")"
      + " attached=\(window.attachedSheet != nil)"
      + " editor=\(desktopEditor?.isVisible == true ? desktopEditor?.title ?? "" : "none")"
      + " active=\(NSApp.isActive) key=\(NSApp.keyWindow?.title ?? "nil")"
  }

  // The window point of an Apple Calendar bar, laid out as WeekRow lays it out.
  private func appleBarPoint(_ externalID: String) -> NSPoint? {
    guard let view = window.contentView else { return nil }
    let weeks = Dates.weeks(nav.date, weekly: nav.weekly)
    let first = weeks[0]
    let last = Dates.add(7, to: weeks.last!)
    let items =
      store.data.entries.flatMap { Layout.occurrences($0, from: first, to: last) } + apple.events
    let size = UserDefaults.standard.object(forKey: "textSize") as? Double ?? 13
    let stride = size + 9
    for week in weeks {
      guard let frame = nav.weekFrames[week],
        let span = Layout.lanes(items, week: week).first(where: {
          $0.occurrence.externalID == externalID
        })
      else { continue }
      let cw = frame.width / 7
      let x = frame.minX + cw * Double(span.column) + 2 + min(24, cw / 2)
      let y = frame.minY + 27 + stride * Double(span.lane) + (stride - 3) / 2
      let local = view.isFlipped ? NSPoint(x: x, y: y) : NSPoint(x: x, y: view.bounds.height - y)
      return view.convert(local, to: nil)
    }
    return nil
  }

  private func runDragCheck(day: Date) async -> Bool {
    var item = Entry(title: "Drag test", start: day, end: day)
    item.allDay = true
    guard store.save(item), let view = window.contentView else { return false }
    await pause(0.6)
    guard let rect = nav.bars.first(where: { $0.event.item.id == item.id })?.rect,
      let week = nav.weekFrames[Dates.week(day)] else { return false }
    let step = week.width / 7
    var followed = false
    for i in 0...6 {
      let type: NSEvent.EventType = i == 0 ? .leftMouseDown : (i == 6 ? .leftMouseUp : .leftMouseDragged)
      let y = view.isFlipped ? rect.midY : view.bounds.height - rect.midY
      let x = rect.midX + step * min(1, CGFloat(i) / 5)
      let point = view.convert(NSPoint(x: x, y: y), to: nil)
      guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: i == 6 ? 0 : 1) else { return false }
      NSApp.sendEvent(event)
      await pause(0.08)
      if i == 5, let card = nav.lift.card {
        followed = card.entry.id == item.id && abs(card.rect.midX - x) < 3
      }
    }
    await pause(0.5)
    let moved = store.data.entries.first { $0.id == item.id }?.start == Dates.add(1, to: day)
    print("INFO Drag followed=\(followed) moved=\(moved) cleared=\(nav.lift.card == nil)")
    let restored = moved && store.undoEvent() && store.data.entries.contains(item)
    if restored { _ = store.undoEvent() }
    return followed && restored && nav.lift.card == nil && pinnedForClickCheck()
  }

  private func runTrashCheck(day: Date) async -> Bool {
    let item = Entry(title: "Trash drag test", start: day, end: day)
    guard store.save(item), let view = window.contentView else { return false }
    await pause(0.6)
    guard let rect = nav.bars.first(where: { $0.event.item.id == item.id })?.rect,
      !nav.trashFrame.isEmpty else { return false }
    let destination = nav.trashFrame
    var highlighted = false
    for i in 0...7 {
      let type: NSEvent.EventType = i == 0 ? .leftMouseDown : (i == 7 ? .leftMouseUp : .leftMouseDragged)
      let progress = min(1, CGFloat(i) / 6)
      let x = rect.midX + (destination.midX - rect.midX) * progress
      let y = rect.midY + (destination.midY - rect.midY) * progress
      let point = view.convert(NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y), to: nil)
      guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: i == 7 ? 0 : 1) else { return false }
      NSApp.sendEvent(event)
      await pause(0.08)
      if i == 6 { highlighted = nav.lift.trashHint?.allowed == true && store.data.entries.contains(item) }
    }
    await pause(0.3)
    let trashed = store.data.trash?.contains { $0.item == item } == true && !store.data.entries.contains(item)
    let restored = trashed && store.undoEvent() && store.data.entries.contains(item)
    print("INFO Trash hover=\(highlighted) trashed=\(trashed) restored=\(restored)")
    if restored { _ = store.undoEvent() }
    return highlighted && restored && nav.lift.trashHint == nil && nav.lift.card == nil && pinnedForClickCheck()
  }

  private func sendClick(_ point: NSPoint) async {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      if let event = NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
      {
        NSApp.sendEvent(event)
      }
      await pause(0.08)
    }
    await pause(0.8)
  }

  // A click through the window server, as from a mouse while another app is active.
  private func postClick(_ point: NSPoint) async {
    let screen = window.convertPoint(toScreen: point)
    let height = NSScreen.screens.first?.frame.maxY ?? 0
    let global = CGPoint(x: screen.x, y: height - screen.y)
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
      CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: global,
        mouseButton: .left)?.post(tap: .cghidEventTap)
      await pause(0.1)
    }
    await pause(1.0)
  }

  private func pinnedForClickCheck() -> Bool {
    isPinned && nav.sheet == nil && window.attachedSheet == nil
      && window.level == PlannerWindow.pinnedLevel
      && !window.ignoresMouseEvents
  }

  private func settingsGear(in view: NSView) -> SettingsGearButton? {
    if let gear = view as? SettingsGearButton { return gear }
    for child in view.subviews {
      if let gear = settingsGear(in: child) { return gear }
    }
    return nil
  }

  private func checkSettingsTabs() async -> Bool {
    guard let panel = nav.inlineSettings ? window : settingsWindow,
      let root = panel.contentView else { return false }
    func tabs(in view: NSView) -> NSSegmentedControl? {
      if let control = view as? NSSegmentedControl, control.segmentCount == 6 { return control }
      for child in view.subviews { if let match = tabs(in: child) { return match } }
      return nil
    }
    let initial = updater.settingsTab
    let originalSize = panel.frame.size
    defer { updater.simulateReleaseForChecks(false); updater.settingsTab = initial }
    for available in [false, true] {
      updater.simulateReleaseForChecks(available)
      for (index, section) in SettingsTabs.sections.enumerated() {
        updater.settingsTab = section.0
        await pause(0.08)
        root.layoutSubtreeIfNeeded()
        guard let control = tabs(in: root), control.selectedSegment == index else { return false }
        let frame = control.convert(control.bounds, to: root)
        print("INFO Settings tab=\(section.0) available=\(available) frame=\(frame) width=\(root.bounds.width)")
        guard panel.frame.size == originalSize, frame.minX >= 12, frame.maxX <= root.bounds.width - 12,
          frame.width >= 460, control.segmentDistribution == .fillEqually else { return false }
      }
    }
    return true
  }

  private func runClickCheck() async -> [(Bool, String)] {
    guard Bundle.main.bundleIdentifier?.contains(".verification") == true else { return [] }
    var results: [(Bool, String)] = []
    let details = "Winter Planner · Apple Calendar"
    let oldDesktop = UserDefaults.standard.bool(forKey: "desktop")
    let oldPass = UserDefaults.standard.bool(forKey: "pass")
    let oldDate = nav.date
    let day = Dates.day(2027, 6, 16)
    let externalID = "synthetic-calendar|synthetic-event|0"
    UserDefaults.standard.set(false, forKey: "pass")
    UserDefaults.standard.set(true, forKey: "desktop")
    applyMode()
    window.orderFrontRegardless()
    let previousLogCount = store.data.logs.count
    let previousAccent = UserDefaults.standard.string(forKey: PlannerAccent.key)
    UserDefaults.standard.set("5856D6", forKey: PlannerAccent.key)
    await pause(0.3)
    results.append((pinnedForClickCheck() && UserDefaults.standard.string(forKey: PlannerAccent.key) == "5856D6",
      "Changing the theme keeps the calendar pinned"))
    UserDefaults.standard.set(previousAccent, forKey: PlannerAccent.key)
    nav.page = .focus
    await pause(0.3)
    store.start(project: store.data.projects.first?.id, entry: nil)
    await pause(0.4)
    results.append((status.button?.title.contains(":") == true, "Running Focus is visible in menu bar"))
    let started = store.data.clock?.started
    for page in [Page.projects, .goals, .stats, .focus] {
      nav.page = page
      await pause(0.3)
    }
    results.append((started != nil && store.data.clock?.started == started && pinnedForClickCheck(),
      "Switching pages preserves a running Focus session and the pin"))
    store.pauseResume()
    await pause(0.3)
    store.stop()
    await pause(0.3)
    results.append((status.button?.title == "", "Stopping Focus clears the menu timer"))
    results.append((store.data.clock == nil && store.data.logs.count > previousLogCount,
      "Focus pause and finish preserve recorded time during transitions"))
    nav.page = .today
    await pause(0.5)
    results.append((pinnedForClickCheck() && nav.date == oldDate && nav.sheet == nil,
      "Today dashboard keeps the pin and the browsed date"))
    nav.calendarMode = 0
    nav.jump(to: day)
    await pause(0.8)
    results.append((pinnedForClickCheck() && nav.page == .calendar && nav.markedDay == day
      && nav.weekFrames[Dates.week(day)] != nil, "Date jump from Today shows the destination week without unpinning"))
    let oldStart = UserDefaults.standard.object(forKey: Dates.sundayKey)
    for sunday in [false, true] {
      UserDefaults.standard.set(sunday, forKey: Dates.sundayKey)
      await pause(0.8)
      let expected = Dates.day(2027, 6, sunday ? 13 : 14)
      results.append((nav.weekFrames[expected] != nil && nav.date == day && pinnedForClickCheck(),
        sunday ? "Switch pinned grid to Sunday without navigating" : "Monday grid before preference change"))
    }
    let previousMotion = UserDefaults.standard.object(forKey: "plannerMotion")
    UserDefaults.standard.set(true, forKey: "plannerMotion")
    await pause(0.15)
    func onlyWeeks(of date: Date) -> Bool {
      Set(nav.weekFrames.keys) == Set(Dates.weeks(date, weekly: false)) && pinnedForClickCheck()
    }
    nav.calendarMode = 1
    await pause(0.8)
    let week = Dates.week(day)
    let weekPoint = nav.weekFrames[week].map { CGPoint(x: $0.minX + $0.width / 14, y: $0.minY + 10) }
    results.append((nav.weekFrames.count == 1 && weekPoint.flatMap { nav.day(at: $0) } == week,
      "Weekly view retains just the visible week and maps its first column"))
    nav.calendarMode = 2
    await pause(0.8)
    results.append((nav.weekFrames.isEmpty && pinnedForClickCheck(), "Timetable clears grid hit targets"))
    nav.calendarMode = 1
    await pause(0.08)
    nav.calendarMode = 0
    await pause(1.2)
    results.append((onlyWeeks(of: day), "Rapid timetable and week changes settle on the month"))
    for page in [Page.today, .plans, .calendar] {
      nav.page = page
      await pause(0.08)
    }
    await pause(1.0)
    results.append((!nav.pageMoving && onlyWeeks(of: day), "Rapid tab reversal restores calendar interaction"))
    let december = Dates.day(2027, 12, 16)
    let january = Dates.day(2028, 1, 16)
    nav.date = december
    await pause(0.8)
    nav.date = january
    await pause(0.9)
    results.append((onlyWeeks(of: january), "Month slide across New Year retains only January hit targets"))
    nav.date = december
    await pause(0.09)
    nav.date = Dates.day(2027, 11, 16)
    await pause(0.09)
    nav.date = january
    await pause(1.2)
    results.append((onlyWeeks(of: january), "Rapid reverse month navigation settles on the last requested month"))
    nav.date = december
    await pause(0.1)
    UserDefaults.standard.set(false, forKey: "plannerMotion")
    nav.jump(to: day)
    await pause(0.7)
    results.append((onlyWeeks(of: day), "Disabling motion during a slide cancels the outgoing month"))
    UserDefaults.standard.set(previousMotion, forKey: "plannerMotion")
    var item = Entry()
    item.title = "Apple synthetic"
    item.start = day
    item.end = day
    apple.showForChecks([Occurrence(item: item, start: day, end: day, externalID: externalID)])
    await pause(0.8)
    print("INFO Before clicks: " + windowState())
    if let point = appleBarPoint(externalID) {
      print("INFO Bar frames", nav.bars.map(\.rect), "viewport", nav.viewport)
      print("INFO Apple Calendar bar at window point \(point)")
      var hit = window.contentView?.hitTest(point)
      var chain: [String] = []
      while let view = hit {
        chain.append("\(type(of: view))(firstMouse=\(view.acceptsFirstMouse(for: nil)))")
        hit = view.superview
      }
      print("INFO Hit chain: " + chain.joined(separator: " < "))
      await sendClick(point)
      print("INFO After an in-app click: " + windowState())
      results.append((pinnedForClickCheck() && desktopEditor?.isVisible == true && desktopEditor?.title == details,
        "First click on an Apple Calendar event opens details and keeps the calendar pinned"))
      let firstEditor = desktopEditor
      desktopEditor?.close()
      NSApp.deactivate()
      await pause(0.6)
      let inactive = !NSApp.isActive
      let frameBefore = window.frame
      let behaviorBefore = window.collectionBehavior
      let gear = window.contentView.flatMap { settingsGear(in: $0) }
      gear?.performClick(nil)
      await pause(0.3)
      results.append((gear != nil && nav.inlineSettings && settingsWindow == nil && pinnedForClickCheck()
        && window.frame == frameBefore && window.collectionBehavior == behaviorBefore
        && (!inactive || !NSApp.isActive),
        "Pinned gear opens inline without a panel, sheet, activation or window movement"))
      results.append((await checkSettingsTabs(), "Six Settings tabs stay inside the window with and without an update"))
      closeInlineSettings()
      await pause(0.2)
      print("INFO Accessibility trusted: \(AXIsProcessTrusted())")
      await postClick(point)
      print("INFO After a window server click: " + windowState())
      if AXIsProcessTrusted() {
        results.append((firstEditor !== desktopEditor && pinnedForClickCheck() && desktopEditor?.isVisible == true && desktopEditor?.title == details,
          "One mouse click from another app opens Apple details and keeps the calendar pinned"))
      }
    } else {
      results.append((false, "Locate the Apple Calendar bar"))
    }
    desktopEditor?.close()
    apple.showForChecks([])
    results.append((await runTrashCheck(day: day), "Drag over trash, release and undo on pinned calendar"))
    results.append((await runDragCheck(day: day), "Pinned drag preview follows the pointer, moves and undoes"))
    UserDefaults.standard.set(oldStart, forKey: Dates.sundayKey)
    nav.date = oldDate
    UserDefaults.standard.set(oldDesktop, forKey: "desktop")
    UserDefaults.standard.set(oldPass, forKey: "pass")
    applyMode(false)
    await pause(0.3)
    return results
  }

  private func runWindowChecks(_ prior: [(Bool, String)]) {
    var failures: [String] = []
    var lines: [String] = []
    func check(_ result: Bool, _ title: String) {
      let line = "\(result ? "PASS" : "FAIL") \(title)"
      lines.append(line)
      print(line)
      if !result { failures.append(title) }
    }
    for (result, title) in prior { check(result, title) }
    check(window.windowNumber > 0 && window.isVisible, "AppKit window ordered on screen")
    check(PlannerMotion.enabled(requested: true, reduce: false)
      && !PlannerMotion.enabled(requested: true, reduce: true)
      && !PlannerMotion.enabled(requested: false, reduce: false)
      && !PlannerMotion.enabled(requested: false, reduce: true),
      "Motion requires app opt-in and respects Reduce Motion")
    for direction in [-1, 1] {
      let from = Dates.day(2028, 1, 1)
      let to = Dates.local.date(byAdding: .month, value: direction, to: from)!
      let turn = PageSlide(from: from, to: to, direction: CGFloat(direction))
      check(turn.position(of: from, progress: 0) == 0 && turn.position(of: to, progress: 1) == 0
        && (0...100).allSatisfy { step in
          let progress = CGFloat(step) / 100
          return abs(turn.position(of: to, progress: progress) - turn.position(of: from, progress: progress)
            - CGFloat(direction)) < 0.00001
        }, "Month faces remain adjacent across the entire slide " + String(direction))
    }
    let surface = Ink.panelShape.path(in: CGRect(x: 0, y: 0, width: 810, height: 490))
    check(!surface.contains(CGPoint(x: 1, y: 1)) && !surface.contains(CGPoint(x: 809, y: 1))
      && surface.contains(CGPoint(x: 405, y: 1)) && surface.contains(CGPoint(x: 1, y: 489))
      && surface.contains(CGPoint(x: 809, y: 489)), "Planner background rounds only the two top corners")
    let emptyReminder = AppleReminders.Draft(row: nil, copy: nil)
    var newReminder = emptyReminder
    newReminder.date = Date.distantPast
    reminders.setWrites(true)
    check(!reminders.allowWrites && !newReminder.changedDeadline(from: emptyReminder),
      "Disconnected reminders block writes and ignore hidden dates")
    var allDayTask = Entry()
    allDayTask.zone = "Pacific/Kiritimati"
    allDayTask.allDay = true
    let abroad = Dates.calendar(TimeZone(identifier: allDayTask.zone)!)
    allDayTask.start = abroad.date(from: DateComponents(year: 2028, month: 2, day: 29))
    newReminder = AppleReminders.Draft(row: nil, copy: allDayTask)
    newReminder.frequency = .weekly
    check(newReminder.deadline?.day == 29 && newReminder.deadline?.hour == nil
      && newReminder.rule == .weekly && newReminder.changedDeadline(from: emptyReminder),
      "Copy preserves the civil day and maps weekly reminder recurrence")
    check(Bundle.main.url(forResource: "PlannerUpdate", withExtension: "py") != nil,
      "Software update helper embedded in the application")
    check(status.button != nil, "Menu bar item created")
    toggleAgenda()
    check(agendaPanel?.isVisible == true && agendaPanel?.hidesOnDeactivate == false,
      "Local mini planner opens without the gallery or an app group")
    toggleAgenda()
    check(agendaPanel?.isVisible == false && window.isVisible, "Closing the mini planner leaves the main window open")
    applyMode(true)
    check(
      window.level.rawValue > Int(CGWindowLevelForKey(.desktopIconWindow))
        && window.level.rawValue < NSWindow.Level.normal.rawValue
        && window.collectionBehavior.contains(.canJoinAllSpaces),
      "Desktop level and Spaces behavior")
    applyMode(false)
    check(window.level == .normal && !window.ignoresMouseEvents, "Interactive window restored")
    if Bundle.main.bundleIdentifier?.contains(".verification") == true {
      let old = UserDefaults.standard.bool(forKey: "pass")
      let oldDesktop = UserDefaults.standard.bool(forKey: "desktop")
      UserDefaults.standard.set(true, forKey: "pass")
      desktop()
      check(window.ignoresMouseEvents, "Click-through active in Desktop Mode")
      _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
      applyMode()
      check(isPinned && UserDefaults.standard.bool(forKey: "pass") && window.level == .normal
        && !window.ignoresMouseEvents && window.isVisible, "Dock temporarily enables editing without changing preferences")
      settings()
      check(nav.inlineSettings && settingsWindow == nil && window.level == .normal,
        "Inline settings keep Dock editing active")
      closeInlineSettings()
      let resign = Notification(name: NSApplication.didResignActiveNotification)
      applicationDidResignActive(resign)
      check(isPinned && window.level == PlannerWindow.pinnedLevel && window.ignoresMouseEvents && window.isVisible,
        "Leaving Dock editing restores click-through and pinning")
      applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
      applyMode()
      check(window.level == PlannerWindow.pinnedLevel && window.ignoresMouseEvents,
        "Activation alone preserves desktop preferences")
      func hiddenCalendarTitles() -> Bool {
        window.titleVisibility == .hidden && window.subtitle.isEmpty
          && window.standardWindowButton(.closeButton) != nil
          && window.standardWindowButton(.miniaturizeButton) != nil
          && window.standardWindowButton(.zoomButton) != nil
      }
      check(hiddenCalendarTitles(), "Calendar titles hidden in click-through mode with window controls")
      func pinnedCalendar(pass: Bool = false) -> Bool {
        isPinned && nav.sheet == nil && window.attachedSheet == nil
          && window.level == PlannerWindow.pinnedLevel
          && window.ignoresMouseEvents == pass
          && window.collectionBehavior.contains(.canJoinAllSpaces)
      }
      quick()
      check(pinnedCalendar(pass: true) && desktopEditor?.isVisible == true
        && desktopEditor?.ignoresMouseEvents == false, "Quick add respects click-through")
      desktopEditor?.close()
      toggleVisible()
      toggleVisible()
      check(window.isVisible && pinnedCalendar(pass: true), "Show planner preserves the pin")
      nav.openSettings()
      let preferences = settingsWindow
      check(preferences?.styleMask.contains(.nonactivatingPanel) == true
        && preferences?.collectionBehavior.contains(.stationary) == true && preferences?.canBecomeKey == true,
        "Desktop settings accept keyboard input without activating the application")
      check(preferences?.isVisible == true && preferences?.level == .normal
        && preferences?.ignoresMouseEvents == false && window.ignoresMouseEvents
        && nav.sheet == nil,
        "Menu fallback keeps settings reachable during click-through")
      nav.openPeriodSettings()
      check(updater.settingsTab == 5, "Period footer opens period settings")
      check(settingsWindow === preferences && window.level == PlannerWindow.pinnedLevel
        && isPinned,
        "Click-through settings reuse the fallback window without lifting the calendar")
      settingsWindow?.close()
      check(isPinned && window.ignoresMouseEvents && settingsWindow?.isVisible == false,
        "Closing settings preserves desktop and pass-through preferences")
      enableCalendarClicks()
      nav.openSettings()
      nav.openPeriodSettings()
      applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
      check(nav.inlineSettings && settingsWindow?.isVisible == false && pinnedCalendar(),
        "Gear and period settings remain in the same desktop window")
      UserDefaults.standard.set(true, forKey: "pass")
      applyMode()
      check(pinnedCalendar(), "Enabling click-through leaves inline settings usable")
      closeInlineSettings()
      check(!nav.inlineSettings && pinnedCalendar(pass: true), "Done restores click-through")
      enableCalendarClicks()
      check(nav.sheet == nil && isPinned && window.level == PlannerWindow.pinnedLevel,
        "Reopening settings with clicks enabled leaves the calendar pinned")
      check(window.level == PlannerWindow.pinnedLevel && !window.ignoresMouseEvents,
        "Pinned calendar accepts input")
      check(hiddenCalendarTitles(), "Calendar titles hidden on clickable desktop")
      let selected = Dates.local.startOfDay(for: Date())
      if let parsed = try? QuickSchedule.parse("내일 오후 3시 수학 공부 2시간", base: selected) {
        nav.present(.newEvent(parsed))
        check(pinnedCalendar() && desktopEditor?.isVisible == true && nav.editorIsOpen()
          && !store.data.entries.contains(where: { $0.id == parsed.id }),
          "Quick draft opens without saving or lifting the pinned calendar")
        desktopEditor?.close()
      } else { check(false, "Parse quick draft") }
      nav.new(selected)
      check(desktopEditor?.isVisible == true && desktopEditor?.level == .normal
        && nav.sheet == nil && window.level == PlannerWindow.pinnedLevel,
        "New event opens separately without lifting the calendar")
      let draft = desktopEditor
      _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
      check(window.level == .normal
        && draft === desktopEditor && draft?.isVisible == true, "Dock preserves the open draft")
      applicationDidResignActive(resign)
      check(pinnedCalendar() && draft === desktopEditor, "Leaving Dock editing preserves draft and calendar clicks")
      _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
      interactive()
      applicationDidResignActive(resign)
      check(!isPinned && window.level == .normal, "Explicit unpin during Dock editing persists")
      nav.new(selected)
      check(draft === desktopEditor && nav.sheet == nil, "Unpinning preserves the single draft")
      desktop()
      showCalendarDay(selected)
      check(draft === desktopEditor, "Second click preserves the open draft")
      desktopEditor?.close()
      var sample = Entry()
      sample.start = selected
      sample.end = selected
      sample.title = "Pinned edit"
      check(store.save(sample), "Create pinned test entry")
      let source = Occurrence(item: sample, start: selected, end: selected)
      nav.selectEvent(source)
      let copiedID = nav.applyGroup(nav.selection, days: 1, minutes: 0, copy: true, store: store)
      check(copiedID != nil && nav.selection.isEmpty && store.data.entries.contains(sample)
        && store.data.entries.contains { $0.id == copiedID && $0.start == Dates.add(1, to: selected) }
        && store.undoEvent() && pinnedCalendar(), "Copy selection and undo while pinned")
      nav.present(.event(sample))
      check(desktopEditor?.isVisible == true && nav.sheet == nil && isPinned,
        "Existing event opens without leaving Desktop Mode")
      desktopEditor?.close()
      let external = Occurrence(item: sample, start: selected, end: Dates.add(3, to: selected),
        externalID: "synthetic-multiday")
      check(!nav.dropInTrash(sample, event: external, copying: false, store: store)
        && !nav.dropInTrash(sample, event: source, copying: true, store: store)
        && store.data.entries.contains(sample), "Trash rejects Apple and Option drags")
      let another = Entry(title: "Second drag", start: selected, end: selected)
      check(store.save(another), "Prepare second trash target")
      nav.selectEvent(source)
      nav.selectEvent(Occurrence(item: another, start: selected, end: selected))
      check(nav.dropInTrash(sample, event: source, copying: false, store: store)
        && nav.selection.isEmpty && !store.data.entries.contains(another) && !store.data.entries.contains(sample)
        && store.undoEvent() && store.data.entries.contains(sample) && store.data.entries.contains(another),
        "Drag selected entries to trash and restore together")
      _ = store.delete(another)
      nav.present(.details(external))
      applyMode()
      check(pinnedCalendar() && desktopEditor?.title == "Winter Planner · Apple Calendar"
        && desktopEditor?.level == .normal && desktopEditor?.isVisible == true,
        "Apple Calendar details do not lift the pinned calendar")
      let details = desktopEditor
      nav.new()
      check(details === desktopEditor && pinnedCalendar(), "Second click preserves Apple details")
      desktopEditor?.close()
      check(pinnedCalendar(), "Closing Apple details preserves the pin")
      var repeated = sample
      repeated.frequency = .daily
      let repeatDay = Layout.occurrences(repeated, from: selected, to: Dates.add(1, to: selected))[0]
      for destination in [Sheet.textbook, .details(repeatDay), .newGoal(Goal()), .newProject(Project()), .newLog(WorkLog(seconds: 1800))] {
        nav.present(destination)
        check(pinnedCalendar() && desktopEditor?.isVisible == true && desktopEditor?.level == .normal
          && desktopEditor?.styleMask.contains(.nonactivatingPanel) == true
          && desktopEditor?.collectionBehavior.contains(.stationary) == true,
          "Separate editor while pinned: " + (desktopEditor?.title ?? "missing"))
        desktopEditor?.close()
      }
      nav.page = .plans
      nav.new()
      check(pinnedCalendar() && desktopEditor?.isVisible == true, "Unscheduled plan stays pinned")
      desktopEditor?.close()
      showDestination("reminders", itemID: nil)
      check(nav.showReminders && pinnedCalendar(), "Reminder link preserves the pin")
      showDestination("today", itemID: nil)
      check(nav.page == .calendar && pinnedCalendar(), "Today link preserves the pin")
      showDestination("item", itemID: sample.id)
      check(pinnedCalendar() && desktopEditor?.isVisible == true, "Item link stays pinned")
      desktopEditor?.close()
      searchEvents()
      check(pinnedCalendar() && desktopEditor?.isVisible == true, "Search keeps the calendar pinned")
      let oldMode = nav.calendarMode
      nav.calendarMode = 2
      nav.jump(to: selected.addingTimeInterval(3600))
      desktopEditor?.close()
      nav.revealCalendar()
      check(pinnedCalendar() && nav.markedDay == selected && nav.calendarMode == 2
        && nav.date == selected, "Search navigation keeps the timetable and marks the local day")
      nav.calendarMode = oldMode
      nav.date = selected
      check(nav.markedDay == nil, "Normal navigation clears the jump highlight")
      store.delete(sample)
      showTrash()
      check(pinnedCalendar() && desktopEditor?.isVisible == true
        && store.data.trash?.contains(where: { $0.id == sample.id }) == true, "Trash opens over the pinned calendar")
      desktopEditor?.close()
      undoEntry()
      check(store.data.entries.contains(sample), "Undo restores deleted event on pinned calendar")
      store.delete(sample)
      showCalendarDay(selected)
      check(desktopEditor?.isVisible == true && window.level == PlannerWindow.pinnedLevel,
        "Day list opens above the pinned monthly calendar")
      desktopEditor?.close()
      interactive()
      applyMode()
      check(!isPinned && window.level == .normal,
        "Explicit Interactive Mode unpins the calendar")
      check(hiddenCalendarTitles(), "Calendar titles stay hidden after restoring normal window style")
      settings()
      check(settingsWindow?.isVisible == true && !nav.inlineSettings, "Normal mode keeps its separate settings window")
      settingsWindow?.close()
      nav.present(.details(external))
      check(nav.sheet?.id == external.id && desktopEditor?.isVisible != true,
        "Normal mode retains Apple details sheet")
      nav.dismissSheet()
      UserDefaults.standard.set(oldDesktop, forKey: "desktop")
      UserDefaults.standard.set(old, forKey: "pass")
      applyMode(false)
      check(!window.ignoresMouseEvents, "Interactive Mode accepts clicks after click-through")
    }
    toggleVisible()
    check(!window.isVisible, "Hide")
    toggleVisible()
    check(window.isVisible && window.level == (isPinned ? PlannerWindow.pinnedLevel : .normal),
      "Show preserves the chosen mode")
    var e = Entry()
    e.title = "한글 입력"
    e.start = Date()
    e.end = e.start
    check(store.save(e), "Create event")
    let originalEntry = e
    e.title += " 수정"
    check(store.save(e, replacing: originalEntry), "Update event")
    let reopened = Store(folder: store.folder)
    check(reopened.data.entries.contains(e), "Reopen stored Korean event")
    store.delete(e)
    check(!store.data.entries.contains(where: { $0.id == e.id }), "Delete event")
    if let i = CommandLine.arguments.firstIndex(of: "--capture"),
      CommandLine.arguments.indices.contains(i + 1), let view = window.contentView,
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
    {
      view.cacheDisplay(in: view.bounds, to: rep)
      try? rep.representation(using: .png, properties: [:])?.write(
        to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    }
    if let report = Bundle.main.object(forInfoDictionaryKey: "PlannerCheckOutput") as? String, probe
    {
      let dir = URL(fileURLWithPath: report)
      try? lines.joined(separator: "\n").write(
        to: dir.appendingPathComponent("window.txt"), atomically: true, encoding: .utf8)
      if let view = window.contentView,
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
      {
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(
          to: dir.appendingPathComponent("calendar.png"))
      }
      if failures.isEmpty {
        beginPerformanceCheck(dir)
        return
      }
    }
    fflush(stdout)
    if !failures.isEmpty { exit(1) }
    if let i = CommandLine.arguments.firstIndex(of: "--hold"),
      CommandLine.arguments.indices.contains(i + 1),
      let seconds = Double(CommandLine.arguments[i + 1])
    {
      DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { NSApp.terminate(nil) }
    } else {
      NSApp.terminate(nil)
    }
  }
  private func beginPerformanceCheck(_ dir: URL) {
    let start = ProcessInfo.processInfo.systemUptime
    var readings = ["elapsed_seconds,cpu_seconds,peak_rss_bytes"]
    func sample() {
      var usage = rusage()
      guard getrusage(RUSAGE_SELF, &usage) == 0 else { return }
      let cpu =
        Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(
          usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
      let elapsed = ProcessInfo.processInfo.systemUptime - start
      readings.append(String(format: "%.3f,%.6f,%ld", elapsed, cpu, usage.ru_maxrss))
      try? readings.joined(separator: "\n").write(
        to: dir.appendingPathComponent("performance.csv"), atomically: true, encoding: .utf8)
    }
    sample()
    _ = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { timer in
      MainActor.assumeIsolated { sample() }
      if ProcessInfo.processInfo.systemUptime - start >= 900 {
        timer.invalidate()
        DispatchQueue.main.async { NSApp.terminate(nil) }
      }
    }
  }

}
