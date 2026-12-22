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
  // Above Finder's icon layer, below ordinary application windows.
  static let pinnedLevel = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)

  weak var calendarStore: Store?
  var undoCalendar: (() -> Bool)?
  var onMonthShortcut: (() -> Void)?

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    // Also accept the physical J key when an input method changes the character.
    let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
    if event.type == .keyDown, flags == [.command], !event.isARepeat,
      !(firstResponder is NSTextView), attachedSheet == nil, isKeyWindow,
      let nav = navigation, nav.page == .calendar, nav.sheet == nil,
      let store = calendarStore, let root = contentView {
      var point = root.convert(mouseLocationOutsideOfEventStream, from: nil)
      if !root.isFlipped { point.y = root.bounds.height - point.y }
      if event.keyCode == 8 {
        if !nav.selection.isEmpty { nav.copyEvents(nav.selection); return true }
        if let bar = nav.bar(at: point) { nav.copyEvents([bar.event]); return true }
      }
      if event.keyCode == 9, nav.canPasteEvents,
        let day = nav.calendarMode == 2 ? nav.hoverDay : nav.day(at: point) {
        nav.pasteEvents(day, store: store)
        return true
      }
    }
    if event.type == .keyDown, flags == [.command], event.keyCode == 6,
      !(firstResponder is NSTextView), attachedSheet == nil, !event.isARepeat,
      undoCalendar?() == true { return true }
    if event.type == .keyDown, flags == [.command, .shift],
      event.keyCode == 38 || event.charactersIgnoringModifiers?.lowercased() == "j",
      let action = onMonthShortcut, attachedSheet == nil {
      if !event.isARepeat { action() }
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  // SwiftUI's scroll document view refuses the first mouse, so AppKit would spend
  // a click on a pinned calendar only on activation. Deliver that click instead.
  weak var navigation: Navigation?
  private var pressedBar: CalendarBar?
  private var priorPresentation: Int?

  private func barForClick(_ event: NSEvent) -> CalendarBar? {
    guard level == Self.pinnedLevel, !ignoresMouseEvents, attachedSheet == nil,
      event.modifierFlags.intersection([.control, .command]).isEmpty, let root = contentView else { return nil }
    var point = root.convert(event.locationInWindow, from: nil)
    if !root.isFlipped { point.y = root.bounds.height - point.y }
    return navigation?.bar(at: point)
  }

  private weak var firstMouseView: NSView?

  override func sendEvent(_ event: NSEvent) {
    if #available(macOS 26.0, *), level == Self.pinnedLevel {
      // Let AppKit dispatch gestures normally. A mouse-up on the same bar
      // can repair a swallowed first click, but never a drag or a control-click.
      switch event.type {
      case .leftMouseDown:
        priorPresentation = navigation?.presentationCount
        pressedBar = barForClick(event)
      case .leftMouseDragged:
        pressedBar = nil
      case .leftMouseUp:
        let pressed = pressedBar
        pressedBar = nil
        super.sendEvent(event)
        if let pressed, priorPresentation == navigation?.presentationCount, pressed == barForClick(event) {
          navigation?.present(.details(pressed.event))
        }
        return
      default: break
      }
      super.sendEvent(event)
      return
    }
    switch event.type {
    case .leftMouseDown:
      firstMouseView = nil
      if level == PlannerWindow.pinnedLevel, !NSApp.isActive || !isKeyWindow,
        let root = contentView, let frame = root.superview,
        let hit = root.hitTest(frame.convert(event.locationInWindow, from: nil)),
        hit !== root, hit.isDescendant(of: root), !hit.acceptsFirstMouse(for: event)
      {
        firstMouseView = hit
        hit.mouseDown(with: event)
        return
      }
    case .leftMouseDragged:
      if let view = firstMouseView {
        view.mouseDragged(with: event)
        return
      }
    case .leftMouseUp:
      if let view = firstMouseView {
        firstMouseView = nil
        view.mouseUp(with: event)
        return
      }
    default: break
    }
    super.sendEvent(event)
  }
}

// Forward the first click to SwiftUI even while another application is active.
@MainActor final class CalendarHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// Create nonactivating panels with the flag already set. Changing that flag
// later can leave the WindowServer activation policy out of sync with AppKit.
@MainActor final class PlannerPanel: NSPanel {
  override var canBecomeKey: Bool { true }

  static func auxiliary(width: CGFloat, height: CGFloat,
    resizable: Bool = false) -> NSWindow {
    var mask: NSWindow.StyleMask = [.titled, .closable]
    if resizable { mask.insert(.resizable) }
    let rect = NSRect(x: 0, y: 0, width: width, height: height)
    // A panel may stay open across desktop mode changes.
    let panel = PlannerPanel(contentRect: rect, styleMask: mask.union(.nonactivatingPanel),
      backing: .buffered, defer: false)
    panel.hidesOnDeactivate = false
    panel.becomesKeyOnlyIfNeeded = false
    panel.isFloatingPanel = false
    panel.level = .normal
    panel.collectionBehavior = [.moveToActiveSpace, .stationary, .ignoresCycle]
    return panel
  }

  static func present(_ window: NSWindow, desktop: Bool) {
    if !desktop && !NSApp.isActive { NSApp.activate() }
    if window.isMiniaturized { window.deminiaturize(nil) }
    if desktop {
      window.orderFrontRegardless()
      // makeKey() can reactivate an inactive app even for a nonactivating panel.
      // In that case let the user's click request keyboard focus instead.
      if NSApp.isActive && !window.ignoresMouseEvents { (window.attachedSheet ?? window).makeKey() }
    } else {
      window.makeKeyAndOrderFront(nil)
    }
  }
}

@MainActor final class DesktopApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let mobile = MobileSharing()
  let updater = SoftwareUpdate()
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
  var monthPanel: NSPanel?
  var monthDate = Date()
  var monthPinned: Bool {
    switch UserDefaults.standard.string(forKey: "monthMode") {
    case "pinned": return true
    case "normal": return false
    default: return isPinned
    }
  }
  var desktopEditor: NSWindow?
  var editorClose: AnyCancellable?
  var settingsWindow: NSWindow?
  var desktopContext: Bool { isPinned || (monthPinned && monthPanel?.isVisible == true) }
  var isPinned: Bool { UserDefaults.standard.bool(forKey: "desktop") }
  // Keep the saved pin for editor routing and the independent month panel.
  private var editingFromDock = false
  private var pendingWidgetURL: URL?

  func application(_ application: NSApplication, open urls: [URL]) {
    guard let url = urls.first(where: {
      $0.scheme == "winterplanner" && ["today", "reminders", "item", "day", "month"].contains($0.host ?? "")
    }) else { return }
    pendingWidgetURL = url
    if window != nil { openWidgetLink() }
  }

  private func openWidgetLink() {
    guard let url = pendingWidgetURL else { return }
    pendingWidgetURL = nil
    if url.host == "month" { showMonthPanel(); return }
    if url.host == "day" {
      guard let date = WidgetMonth.linkDate(url.lastPathComponent) else { return }
      showCalendarDay(date)
      return
    }
    showDestination(url.host ?? "today", itemID: UUID(uuidString: url.lastPathComponent))
  }

  func showCalendarDay(_ date: Date) {
    if isPinned || monthPinned {
      showDesktopEditor(.day(date))
      return
    }
    revealPlanner()
    guard nav.sheet == nil, window.attachedSheet == nil else { return }
    nav.page = .calendar
    nav.date = date
    nav.present(.day(date))
  }

  func showDestination(_ destination: String, itemID: UUID?) {
    if isPinned && destination == "item", let id = itemID,
      let entry = store.data.entries.first(where: { $0.id == id }) {
      showDesktopEditor(.event(entry))
      return
    }
    revealPlanner()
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
      nav.present(.event(item))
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
    lockFD = open(folder.appendingPathComponent("instance.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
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
    reminders.desktopContext = { [weak self] in self?.desktopContext == true }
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
    nav.undoEntry = { [weak self] in self?.undoEntry() }
    nav.openSettings = { [weak self] in self?.settings() }
    nav.openPeriodSettings = { [weak self] in
      self?.updater.settingsTab = 5
      self?.settings()
    }
    nav.openMonth = { [weak self] in self?.showMonthPanel() }
    planner.navigation = nav
    planner.calendarStore = store
    planner.onMonthShortcut = nav.openMonth
    planner.undoCalendar = { [weak self] in
      guard let self, self.nav.sheet == nil, self.desktopEditor?.isVisible != true else { return false }
      return self.store.undoEvent()
    }
    nav.$sheet.sink { [weak self] sheet in
      self?.apple.showDetail(sheet?.detailDate)
    }.store(in: &observers)
    nav.presentPinned = { [weak self] sheet in
      guard let self, self.isPinned || self.desktopEditor?.isVisible == true, self.nav.sheet == nil else { return false }
      self.showDesktopEditor(sheet)
      return true
    }
    // Keep a short name for system window lists and preserve the native controls.
    window.title = "Planner"
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    for name in [NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification] {
      NotificationCenter.default.publisher(for: name, object: window)
        .sink { [weak self] _ in self?.endDockEditing() }.store(in: &observers)
    }
    window.isOpaque = false
    window.backgroundColor = .clear
    window.contentMinSize = NSSize(width: 810, height: 490)
    window.center()
    let originalFrame = window.frame
    window.contentView = CalendarHostingView(
      rootView: Root().environmentObject(store).environmentObject(nav).environmentObject(apple)
        .environmentObject(reminders).environmentObject(alerts).environmentObject(mobile).plannerTheme())
    window.setFrame(originalFrame, display: false)
    if !probe { window.setFrameAutosaveName("WinterPlanner.Main") }
    if !probe {
      alerts.install()
      WidgetSharing.publishAccent(PlannerAccent(UserDefaults.standard.string(forKey: PlannerAccent.key)))
      WidgetSharing.refreshAfterUpgrade()
      let entries = store.$data.map(\.entries).removeDuplicates()
      entries.combineLatest(apple.$hiddenLocal.removeDuplicates()).sink { rows, hidden in
        WidgetSharing.publish(rows.filter { !hidden.contains($0.id) })
      }.store(in: &observers)
      entries.sink { [weak self] entries in
        if self?.alerts.enabled == true { self?.alerts.update(entries) }
      }.store(in: &observers)
      for name in [
        NSNotification.Name.NSCalendarDayChanged, NSNotification.Name.NSSystemTimeZoneDidChange,
      ] {
        NotificationCenter.default.publisher(for: name).receive(on: RunLoop.main).sink {
          [weak self] _ in
          guard let self else { return }
          WidgetSharing.publish(self.apple.visible(self.store.data.entries))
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
    watchFocus()
    applyMode()
    if pendingWidgetURL != nil {
      openWidgetLink()
    } else if UserDefaults.standard.bool(forKey: "desktop") && !probe {
      window.orderFrontRegardless()
    } else {
      window.makeKeyAndOrderFront(nil)
      NSApp.activate()
    }
    if !probe && UserDefaults.standard.bool(forKey: "showDesktopMonth") { showMonthPanel() }
    if !probe && UserDefaults.standard.bool(forKey: "showDesktopAgenda") { toggleAgenda() }
    NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(
      on: RunLoop.main
    ).sink { [weak self] _ in self?.applyMode() }.store(in: &observers)
    if !probe { updater.start(self) }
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
      "Load your December 2026–February 2027 academic plan, or start with an empty calendar. You can add the winter plan later in 설정 → 데이터."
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
    let monthItem = app.addItem(withTitle: "큰 월간 달력", action: #selector(showMonthPanel), keyEquivalent: "j")
    monthItem.keyEquivalentModifierMask = [.command, .shift]
    monthItem.target = self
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
    edit.addItem(.separator())
    edit.addItem(withTitle: "일정 검색…", action: #selector(searchEvents), keyEquivalent: "f").target = self
    edit.addItem(withTitle: "휴지통…", action: #selector(showTrash), keyEquivalent: "").target = self
    edit.addItem(withTitle: "일정 변경 실행 취소", action: #selector(undoEntry), keyEquivalent: "").target = self
    NSApp.mainMenu = main
  }
  func applyMode(_ override: Bool? = nil) {
    guard window != nil else { return }
    // The pin belongs to the calendars, independently of any open editor.
    if !isPinned || override != nil { editingFromDock = false }
    let desktop = override ?? (isPinned && !editingFromDock)
    let pass = UserDefaults.standard.bool(forKey: "pass")
    window.level = desktop ? PlannerWindow.pinnedLevel : .normal
    window.collectionBehavior =
      desktop ? [.canJoinAllSpaces, .stationary, .ignoresCycle] : [.moveToActiveSpace, .managed]
    window.ignoresMouseEvents = desktop && pass
    window.hasShadow = !desktop
    guard let panel = monthPanel else { return }
    let pin = override ?? monthPinned
    let locked = UserDefaults.standard.bool(forKey: "monthLocked")
    let borderless = UserDefaults.standard.bool(forKey: "monthBorderless")
    var mask: NSWindow.StyleMask = borderless ? [.borderless] : [.titled, .closable]
    mask.insert(.nonactivatingPanel)
    if !locked { mask.insert(.resizable) }
    if panel.styleMask != mask {
      let frame = panel.frame
      panel.styleMask = mask
      panel.setFrame(frame, display: true)
    }
    panel.isMovableByWindowBackground = borderless && !locked
    panel.isMovable = !locked
    panel.hasShadow = !pin && !borderless
    panel.level = pin ? PlannerWindow.pinnedLevel : .normal
    let monthPass = UserDefaults.standard.string(forKey: "monthMode") == "pinned"
      ? UserDefaults.standard.bool(forKey: "monthPass") : pass
    panel.ignoresMouseEvents = pin && monthPass
    if !borderless { panel.titleVisibility = .hidden }
  }

  @objc func enableCalendarClicks() {
    UserDefaults.standard.set(false, forKey: "pass")
    UserDefaults.standard.set(false, forKey: "monthPass")
    applyMode()
  }

  private var focusTick: AnyCancellable?
  private var lastPhase: String?

  private func watchFocus() {
    store.$data.map(\.clock).removeDuplicates().receive(on: RunLoop.main).sink { [weak self] _ in
      guard let self else { return }
      self.focusTick = nil
      self.refreshFocus(at: Date())
      guard let clock = self.store.data.clock,
        clock.started != nil || (clock.restUntil ?? .distantPast) > Date() else { return }
      self.focusTick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
        .sink { [weak self] now in self?.refreshFocus(at: now) }
    }.store(in: &observers)
  }

  func refreshFocus(at now: Date) {
    let update = updater.available ? " ↑" : ""
    let transitioned = store.beginBreakIfDue(at: now)
    guard let clock = store.data.clock else {
      status.button?.title = update
      status.button?.toolTip = "Winter Planner"
      lastPhase = nil
      return
    }
    let phase = clock.phase(now)
    if !probe && (transitioned || (lastPhase == "휴식 중" && phase == "휴식 완료")) {
      NSSound.beep()
    }
    lastPhase = phase
    let prefix = clock.restUntil != nil ? "휴식 " : clock.started == nil ? "Ⅱ " : ""
    status.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    status.button?.imagePosition = .imageLeading
    status.button?.title = " " + prefix + stopwatch(clock.displaySeconds(now)) + update
    status.button?.toolTip = [clock.studyBook?.title, phase].compactMap { $0 }.joined(separator: " · ")
    if phase == "휴식 완료" { focusTick = nil }
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func item(_ name: String, _ action: Selector) {
      menu.addItem(withTitle: name, action: action, keyEquivalent: "").target = self
    }
    item(window.isVisible && !window.isMiniaturized ? "Hide planner" : "Show planner",
      #selector(toggleVisible))
    item(agendaPanel?.isVisible == true ? "미니 플래너 숨기기" : "바탕화면 미니 플래너", #selector(toggleAgenda))
    item("큰 월간 달력 열기", #selector(showMonthPanel))
    item("Desktop Mode", #selector(desktop))
    if window.ignoresMouseEvents || monthPanel?.ignoresMouseEvents == true {
      item("바탕화면 클릭 허용", #selector(enableCalendarClicks))
    }
    item("Interactive Mode", #selector(interactive))
    menu.addItem(.separator())
    item("일정 검색…", #selector(searchEvents))
    item("휴지통…", #selector(showTrash))
    item("Quick add…", #selector(quick))
    item(updater.available ? "새 버전 설치…" : "소프트웨어 업데이트…", #selector(showUpdates))
    item("Settings…", #selector(settings))
    if store.data.clock != nil {
      let label = store.data.clock?.restUntil != nil ? "다음 집중 시작" :
        (store.data.clock?.started == nil ? "계속" : "일시정지")
      item(label, store.data.clock?.restUntil == nil ? #selector(pause) : #selector(nextInterval))
      item("Stop focus", #selector(stop))
    } else {
      item("Start focus", #selector(start))
    }
    menu.addItem(.separator())
    item("Quit Winter Planner", #selector(quit))
  }
  @objc func toggleVisible() {
    if window.isVisible && !window.isMiniaturized {
      window.orderOut(nil)
      endDockEditing()
    } else { revealPlanner() }
  }
  @objc func desktop() {
    editingFromDock = false
    UserDefaults.standard.set(true, forKey: "desktop")
    applyMode()
    window.orderFrontRegardless()
  }
  // Only the explicit Interactive Mode command changes the saved preference.
  @objc func interactive() {
    if !probe || Bundle.main.bundleIdentifier?.contains(".verification") == true {
      UserDefaults.standard.set(false, forKey: "desktop")
    }
    revealPlanner()
  }

  private func revealPlanner() {
    applyMode()
    if window.isMiniaturized { window.deminiaturize(nil) }
    if isPinned && !editingFromDock {
      window.orderFrontRegardless()
      if let editor = desktopEditor, editor.isVisible { PlannerPanel.present(editor, desktop: true) }
      return
    }
    if !NSApp.isActive { NSApp.activate() }
    window.makeKeyAndOrderFront(nil)
    window.attachedSheet?.makeKeyAndOrderFront(nil)
    if editingFromDock, let editor = desktopEditor, editor.isVisible {
      PlannerPanel.present(editor, desktop: false)
    }
  }

  private func endDockEditing() {
    guard editingFromDock else { return }
    editingFromDock = false
    applyMode()
  }

  // Switching to a planner panel changes the key window, not the active app.
  func applicationDidResignActive(_ notification: Notification) {
    endDockEditing()
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    if !probe { reminders.refresh() }
    if let panel = monthPanel, NSApp.currentEvent?.window === panel { return }
    if isPinned || settingsWindow?.isKeyWindow == true || monthPanel?.isKeyWindow == true
      || desktopEditor?.isKeyWindow == true { return }
    // Command-Tab and activation from another process need not send a Dock reopen.
    guard let window, window.attachedSheet == nil, nav.sheet == nil,
      NSApp.modalWindow == nil, window.isVisible || window.isMiniaturized else { return }
    revealPlanner()
  }
  @objc func quick() {
    if !isPinned { revealPlanner() }
    nav.new(Date())
  }
  @objc func searchEvents() { openLibrary(false) }
  @objc func showTrash() { openLibrary(true) }
  @objc func undoEntry() {
    guard nav.sheet == nil, desktopEditor?.isVisible != true, store.undoTitle != nil else { NSSound.beep(); return }
    store.undoEvent()
  }
  private func openLibrary(_ trash: Bool) {
    if isPinned || monthPanel?.isKeyWindow == true || desktopEditor?.isVisible == true {
      showDesktopEditor(.library(trash))
    } else {
      revealPlanner()
      guard nav.sheet == nil, window.attachedSheet == nil else { return }
      nav.present(.library(trash))
    }
  }
  @objc func showUpdates() {
    updater.settingsTab = 4
    settings()
  }
  @objc func settings() {
    // A sheet would lift the calendar out of its desktop layer. Keep all
    // settings actions on a separate, clickable window even in pass-through mode.
    let desktop = desktopContext
    if settingsWindow == nil {
      let panel = PlannerPanel.auxiliary(width: 520, height: 520)
      panel.title = "Winter Planner · Settings"
      panel.isReleasedWhenClosed = false
      let settingsHost = NSHostingView(rootView:
        SettingsView(updater: updater, hostWindow: { [weak panel] in panel }, closeWindow: { [weak panel] in panel?.close() })
          .environmentObject(store).environmentObject(nav).environmentObject(apple)
          .environmentObject(reminders).environmentObject(alerts).environmentObject(mobile).plannerTheme())
      settingsHost.sizingOptions = []
      panel.contentView = settingsHost
      panel.center()
      if !probe { panel.setFrameAutosaveName("WinterPlanner.Settings") }
      panel.setContentSize(NSSize(width: 520, height: 520))
      settingsWindow = panel
    }
    if let settingsWindow { PlannerPanel.present(settingsWindow, desktop: desktop) }
  }
  @objc func start() {
    let minutes = UserDefaults.standard.integer(forKey: "focusIntervalMinutes")
    store.start(project: nil, entry: nil, focusMinutes: [25, 50].contains(minutes) ? minutes : nil)
  }
  @objc func pause() {
    if store.data.clock?.restUntil == nil { store.pauseResume() }
  }
  @objc func nextInterval() {
    if store.data.clock?.restUntil != nil { store.pauseResume() }
  }
  @objc func stop() { store.stop() }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    guard window != nil else { return true }
    editingFromDock = isPinned
    revealPlanner()
    return false
  }
  func applicationWillTerminate(_ notification: Notification) {
    focusTick = nil
    if !probe { WidgetSharing.flushAccent() }
    if lockFD >= 0 { close(lockFD) }
    if let temporary { try? FileManager.default.removeItem(at: temporary) }
  }
}
