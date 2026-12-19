import AppKit
import Darwin

@MainActor extension DesktopApp {
  func runCheck() {
    var failures: [String] = []
    var lines: [String] = []
    func check(_ result: Bool, _ title: String) {
      let line = "\(result ? "PASS" : "FAIL") \(title)"
      lines.append(line)
      print(line)
      if !result { failures.append(title) }
    }
    check(window.windowNumber > 0 && window.isVisible, "AppKit window ordered on screen")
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
      check(isPinned && window.level == PlannerWindow.pinnedLevel && window.ignoresMouseEvents && window.isVisible,
        "Dock reopen preserves click-through and pinning")
      desktop()
      applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
      applyMode()
      check(window.level == PlannerWindow.pinnedLevel && window.ignoresMouseEvents,
        "Activation alone preserves desktop preferences")
      showMonthPanel()
      func pinnedCalendars(pass: Bool = false) -> Bool {
        isPinned && nav.sheet == nil && window.attachedSheet == nil
          && window.level == PlannerWindow.pinnedLevel && monthPanel?.level == PlannerWindow.pinnedLevel
          && window.ignoresMouseEvents == pass && monthPanel?.ignoresMouseEvents == pass
          && window.collectionBehavior.contains(.canJoinAllSpaces)
      }
      quick()
      check(pinnedCalendars(pass: true) && desktopEditor?.isVisible == true
        && desktopEditor?.ignoresMouseEvents == false, "Quick add respects click-through")
      desktopEditor?.close()
      toggleVisible()
      toggleVisible()
      check(window.isVisible && pinnedCalendars(pass: true), "Show planner preserves both pins")
      nav.openSettings()
      let preferences = settingsWindow
      check(preferences?.isVisible == true && preferences?.level == .normal
        && preferences?.ignoresMouseEvents == false && window.ignoresMouseEvents
        && monthPanel?.ignoresMouseEvents == true && nav.sheet == nil,
        "Gear opens clickable settings without changing desktop click-through")
      settings()
      check(settingsWindow === preferences && window.level == PlannerWindow.pinnedLevel
        && monthPanel?.level == PlannerWindow.pinnedLevel && isPinned,
        "Menu and keyboard reuse the gear window without lifting either calendar")
      settingsWindow?.close()
      check(isPinned && window.ignoresMouseEvents && settingsWindow?.isVisible == false,
        "Closing settings preserves desktop and pass-through preferences")
      enableCalendarClicks()
      settings()
      applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
      settingsWindow?.close()
      check(nav.sheet == nil && isPinned && window.level == PlannerWindow.pinnedLevel,
        "Reopening settings with clicks enabled leaves the calendar pinned")
      check(window.level == PlannerWindow.pinnedLevel && !window.ignoresMouseEvents
        && monthPanel?.level == PlannerWindow.pinnedLevel && monthPanel?.ignoresMouseEvents == false,
        "Both pinned calendars accept input")
      let selected = Dates.local.startOfDay(for: Date())
      nav.new(selected)
      check(desktopEditor?.isVisible == true && desktopEditor?.level == .normal
        && nav.sheet == nil && window.level == PlannerWindow.pinnedLevel,
        "New event opens separately without lifting the calendar")
      let draft = desktopEditor
      showCalendarDay(selected)
      check(draft === desktopEditor, "Second click preserves the open draft")
      desktopEditor?.close()
      var sample = Entry()
      sample.start = selected
      sample.end = selected
      sample.title = "Pinned edit"
      check(store.save(sample), "Create pinned test entry")
      nav.present(.event(sample))
      check(desktopEditor?.isVisible == true && nav.sheet == nil && isPinned,
        "Existing event opens without leaving Desktop Mode")
      desktopEditor?.close()
      let external = Occurrence(item: sample, start: selected, end: Dates.add(3, to: selected),
        externalID: "synthetic-multiday")
      nav.present(.details(external))
      applyMode()
      check(pinnedCalendars() && desktopEditor?.title == "Winter Planner · Apple Calendar"
        && desktopEditor?.level == .normal && desktopEditor?.isVisible == true,
        "Apple Calendar details do not lift either pinned calendar")
      let details = desktopEditor
      nav.new()
      check(details === desktopEditor && pinnedCalendars(), "Second click preserves Apple details")
      desktopEditor?.close()
      check(pinnedCalendars(), "Closing Apple details preserves both pins")
      for destination in [Sheet.goal(Goal()), .project(Project()), .log(WorkLog(seconds: 1800))] {
        nav.present(destination)
        check(pinnedCalendars() && desktopEditor?.isVisible == true && desktopEditor?.level == .normal,
          "Separate editor while pinned: " + (desktopEditor?.title ?? "missing"))
        desktopEditor?.close()
      }
      nav.page = .plans
      nav.new()
      check(pinnedCalendars() && desktopEditor?.isVisible == true, "Unscheduled plan stays pinned")
      desktopEditor?.close()
      showDestination("reminders", itemID: nil)
      check(nav.showReminders && pinnedCalendars(), "Reminder link preserves both pins")
      showDestination("today", itemID: nil)
      check(nav.page == .calendar && pinnedCalendars(), "Today link preserves both pins")
      showDestination("item", itemID: sample.id)
      check(pinnedCalendars() && desktopEditor?.isVisible == true, "Item link stays pinned")
      desktopEditor?.close()
      store.delete(sample.id)
      showCalendarDay(selected)
      check(desktopEditor?.isVisible == true && monthPanel?.level == PlannerWindow.pinnedLevel,
        "Day list opens above the pinned monthly calendar")
      desktopEditor?.close()
      interactive()
      check(!isPinned && window.level == .normal && monthPanel?.level == .normal,
        "Explicit Interactive Mode unpins both calendars")
      nav.present(.details(external))
      check(nav.sheet?.id == external.id && desktopEditor?.isVisible != true,
        "Normal mode retains Apple details sheet")
      nav.dismissSheet()
      monthPanel?.close()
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
    e.title += " 수정"
    check(store.save(e), "Update event")
    let reopened = Store(folder: store.folder)
    check(reopened.data.entries.contains(e), "Reopen stored Korean event")
    store.delete(e.id)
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
