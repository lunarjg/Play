import AppKit
import Combine
import Darwin
import SwiftUI

@main enum WinterPlanner {
  @MainActor static func main() {
    let app = NSApplication.shared
    let delegate = DesktopApp()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
  }
}

@MainActor final class PlannerWindow: NSWindow {
  var onDesktopClick: (() -> Void)?

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown { prepareForClick() }
    super.sendEvent(event)
  }

  func prepareForClick() {
    // A desktop window can receive a click while this app is already active.
    if level.rawValue < NSWindow.Level.normal.rawValue {
      onDesktopClick?()
    }
  }
}

@MainActor final class DesktopApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let mobile = MobileSharing()
  let nav = Navigation()
  let apple = AppleCalendar()
  let reminders = AppleReminders()
  let alerts = LocalAlerts()
  let probe =
    CommandLine.arguments.contains("--window-check")
    || (Bundle.main.bundleIdentifier?.hasPrefix("io.github.lunarjg.WinterPlanner.verification")
      == true)
  var window: NSWindow!, status: NSStatusItem!, store: Store!
  var observers = Set<AnyCancellable>()
  var lockFD: Int32 = -1
  var temporary: URL?
  var agendaPanel: NSPanel?
  private var pendingWidgetURL: URL?

  func application(_ application: NSApplication, open urls: [URL]) {
    guard let url = urls.first(where: {
      $0.scheme == "winterplanner" && ["today", "reminders", "item"].contains($0.host ?? "")
    }) else { return }
    pendingWidgetURL = url
    if window != nil { openWidgetLink() }
  }

  private func openWidgetLink() {
    guard let url = pendingWidgetURL else { return }
    pendingWidgetURL = nil
    showDestination(url.host ?? "today", itemID: UUID(uuidString: url.lastPathComponent))
  }

  func showDestination(_ destination: String, itemID: UUID?) {
    interactive()
    // Do not overwrite an edit in progress or execute mutations from a URL.
    guard nav.sheet == nil, window.attachedSheet == nil else { return }
    nav.date = Date()
    nav.page = .calendar
    if destination == "reminders" {
      nav.showReminders = true
      nav.page = .plans
    } else if destination == "item", let id = itemID,
      let item = store.data.entries.first(where: { $0.id == id })
    {
      nav.sheet = .event(item)
    }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    let folder: URL
    if probe {
      folder = FileManager.default.temporaryDirectory.appendingPathComponent(
        "WinterPlanner-test-" + UUID().uuidString)
      temporary = folder
    } else {
      folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WinterPlanner")
    }
    do {
      try FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    } catch {
      NSAlert(error: error).runModal()
      NSApp.terminate(nil)
      return
    }
    lockFD = open(folder.appendingPathComponent("instance.lock").path, O_CREAT | O_RDWR, 0o600)
    guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else {
      if !probe {
        for other in NSRunningApplication.runningApplications(
          withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        where other.processIdentifier != getpid() { other.activate(options: []) }
      }
      NSApp.terminate(nil)
      return
    }
    store = Store(folder: folder)
    mobile.start(store, resume: !probe)
    if !probe { reminders.start() }
    if probe {
      _ = store.change(Winter.load)
      nav.date = Winter.date(12, 21)
    }
    let planner = PlannerWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1110, height: 690),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    window = planner
    planner.onDesktopClick = { [weak self] in self?.interactive() }
    window.title = "Winter Planner"
    window.isReleasedWhenClosed = false
    window.isOpaque = false
    window.backgroundColor = .clear
    window.contentMinSize = NSSize(width: 810, height: 490)
    window.center()
    let originalFrame = window.frame
    window.contentView = NSHostingView(
      rootView: Root().environmentObject(store).environmentObject(nav).environmentObject(apple)
        .environmentObject(reminders).environmentObject(alerts).environmentObject(mobile))
    window.setFrame(originalFrame, display: false)
    if !probe { window.setFrameAutosaveName("WinterPlanner.Main") }
    if !probe {
      alerts.install()
      WidgetSharing.refreshAfterUpgrade()
      store.$data.map(\.entries).removeDuplicates().sink { [weak self] entries in
        WidgetSharing.publish(entries)
        if self?.alerts.enabled == true { self?.alerts.update(entries) }
      }.store(in: &observers)
      for name in [
        NSNotification.Name.NSCalendarDayChanged, NSNotification.Name.NSSystemTimeZoneDidChange,
      ] {
        NotificationCenter.default.publisher(for: name).receive(on: RunLoop.main).sink {
          [weak self] _ in
          guard let self else { return }
          WidgetSharing.publish(self.store.data.entries)
          if self.alerts.enabled { self.alerts.update(self.store.data.entries) }
        }.store(in: &observers)
      }
    }
    buildMenu()
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.image = NSImage(
      systemSymbolName: "calendar", accessibilityDescription: "Winter Planner")
    status.menu = NSMenu()
    status.menu?.delegate = self
    applyMode()
    if pendingWidgetURL != nil {
      openWidgetLink()
    } else if UserDefaults.standard.bool(forKey: "desktop") && !probe {
      window.orderFrontRegardless()
    } else {
      window.makeKeyAndOrderFront(nil)
      NSApp.activate()
    }
    if !probe && UserDefaults.standard.bool(forKey: "showDesktopAgenda") { toggleAgenda() }
    NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(
      on: RunLoop.main
    ).sink { [weak self] _ in self?.applyMode() }.store(in: &observers)
    nav.$sheet.receive(on: RunLoop.main).sink { [weak self] _ in self?.applyMode() }.store(
      in: &observers)
    if probe {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.runCheck() }
    } else if !UserDefaults.standard.bool(forKey: "welcomed") && !store.blocked {
      DispatchQueue.main.async { self.welcome() }
    }
  }
  func welcome() {
    let alert = NSAlert()
    alert.messageText = "Start your planner"
    alert.informativeText =
      "Load your December 2026–February 2027 academic plan, or start with an empty calendar. You can add the winter plan later in Settings → Data."
    alert.addButton(withTitle: "Load winter plan")
    alert.addButton(withTitle: "Start empty")
    alert.beginSheetModal(for: window) { r in
      if r == .alertFirstButtonReturn, self.store.change(Winter.load) {
        self.nav.date = Winter.date(12, 21)
      }
      UserDefaults.standard.set(true, forKey: "welcomed")
    }
  }
  func buildMenu() {
    let main = NSMenu()
    let app = NSMenu()
    let edit = NSMenu()
    let appItem = NSMenuItem()
    main.addItem(appItem)
    appItem.submenu = app
    app.addItem(withTitle: "바탕화면 미니 플래너", action: #selector(toggleAgenda), keyEquivalent: "j")
      .target = self
    app.addItem(withTitle: "Interactive Mode", action: #selector(interactive), keyEquivalent: "i")
      .target = self
    app.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target =
      self
    app.addItem(
      withTitle: "Quit Winter Planner", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
    main.addItem(editItem)
    editItem.submenu = edit
    for (name, sel, key) in [
      ("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
      ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
    ] { edit.addItem(withTitle: name, action: Selector(sel), keyEquivalent: key) }
    NSApp.mainMenu = main
  }
  func applyMode(_ override: Bool? = nil) {
    guard window != nil else { return }
    let desktop = override ?? (UserDefaults.standard.bool(forKey: "desktop") && nav.sheet == nil)
    window.level =
      desktop ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1) : .normal
    window.collectionBehavior =
      desktop ? [.canJoinAllSpaces, .stationary, .ignoresCycle] : [.moveToActiveSpace, .managed]
    window.ignoresMouseEvents = desktop && UserDefaults.standard.bool(forKey: "pass")
    window.subtitle = window.ignoresMouseEvents ? "Click-through on · Click the Dock icon to edit" : ""
    window.hasShadow = !desktop
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func item(_ name: String, _ action: Selector) {
      menu.addItem(withTitle: name, action: action, keyEquivalent: "").target = self
    }
    item(window.isVisible && !window.isMiniaturized ? "Hide planner" : "Show planner",
      #selector(toggleVisible))
    item(agendaPanel?.isVisible == true ? "미니 플래너 숨기기" : "바탕화면 미니 플래너", #selector(toggleAgenda))
    item("Desktop Mode", #selector(desktop))
    item("Interactive Mode", #selector(interactive))
    menu.addItem(.separator())
    item("Quick add…", #selector(quick))
    item("Settings…", #selector(settings))
    if store.data.clock != nil {
      item(store.data.clock?.started == nil ? "Resume focus" : "Pause focus", #selector(pause))
      item("Stop focus", #selector(stop))
    } else {
      item("Start focus", #selector(start))
    }
    menu.addItem(.separator())
    item("Quit Winter Planner", #selector(quit))
  }
  @objc func toggleVisible() {
    if window.isVisible && !window.isMiniaturized { window.orderOut(nil) } else { interactive() }
  }
  @objc func desktop() {
    UserDefaults.standard.set(true, forKey: "desktop")
    applyMode()
    window.orderFrontRegardless()
  }
  @objc func interactive() {
    showForEditing()
    if !NSApp.isActive { NSApp.activate() }
  }
  private func showForEditing() {
    if !probe || Bundle.main.bundleIdentifier?.contains(".verification") == true {
      UserDefaults.standard.set(false, forKey: "desktop")
    }
    applyMode(false)
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
    window.attachedSheet?.makeKeyAndOrderFront(nil)
  }
  func applicationDidBecomeActive(_ notification: Notification) {
    if !probe { reminders.refresh() }
    // Command-Tab and activation from another process need not send a Dock reopen.
    guard let window, window.attachedSheet == nil, nav.sheet == nil,
      NSApp.modalWindow == nil, window.isVisible || window.isMiniaturized else { return }
    showForEditing()
  }
  @objc func quick() {
    interactive()
    nav.new(Date())
  }
  @objc func settings() {
    nav.sheet = .settings
    applyMode(false)
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
  }
  @objc func start() { store.start(project: nil, entry: nil) }
  @objc func pause() { store.pauseResume() }
  @objc func stop() { store.stop() }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    // A Dock click must also recover a visible window behind Finder or passing clicks through.
    guard window != nil else { return true }
    interactive()
    return false
  }
  func applicationWillTerminate(_ notification: Notification) {
    if lockFD >= 0 { close(lockFD) }
    if let temporary { try? FileManager.default.removeItem(at: temporary) }
  }
}
