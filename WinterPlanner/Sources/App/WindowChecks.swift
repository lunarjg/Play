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
      window.level.rawValue == Int(CGWindowLevelForKey(.desktopWindow)) + 1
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
      check(window.level == .normal && !window.ignoresMouseEvents && window.isVisible,
        "Dock reopen restores interaction even for a visible click-through window")
      desktop()
      applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
      applyMode()
      check(window.level == .normal && !window.ignoresMouseEvents
        && !window.collectionBehavior.contains(.ignoresCycle),
        "App activation restores normal window stacking and mouse input")
      UserDefaults.standard.set(false, forKey: "pass")
      desktop()
      (window as? PlannerWindow)?.prepareForClick()
      check(window.level == .normal && !UserDefaults.standard.bool(forKey: "desktop"),
        "Clicking the desktop window restores ordinary stacking")
      UserDefaults.standard.set(oldDesktop, forKey: "desktop")
      UserDefaults.standard.set(old, forKey: "pass")
      applyMode(false)
      check(!window.ignoresMouseEvents, "Interactive Mode accepts clicks after click-through")
    }
    toggleVisible()
    check(!window.isVisible, "Hide")
    toggleVisible()
    check(window.isVisible && window.level == .normal && !window.ignoresMouseEvents,
      "Show returns to an editable normal window")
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
