import Combine
import AppKit
import SwiftUI

// A separate, non-activating window, independent of WidgetKit and shared containers.
private struct DesktopAgenda: View {
  @Environment(\.plannerAccent) private var accent
  @Environment(\.colorScheme) private var scheme
  @ObservedObject var apple: AppleCalendar
  @ObservedObject var store: Store
  let select: (String, UUID?) -> Void
  let close: () -> Void

  var body: some View {
    TimelineView(.everyMinute) { clock in
      let month = PlannerMonth(clock.date)
      let agenda = WidgetAgenda.make(apple.visible(store.data.entries), on: clock.date)
      VStack(spacing: 9) {
        HStack {
          Button { select("today", nil) } label: {
            Label("Winter Planner", systemImage: "snowflake").font(.headline)
          }
          Spacer()
          Text(clock.date, format: .dateTime.month().day().weekday()).font(.caption)
          Button(action: close) { Image(systemName: "xmark.circle.fill") }
            .accessibilityLabel("닫기")
        }.foregroundStyle(accent)
        Divider()
        HStack(alignment: .top, spacing: 14) {
          VStack(spacing: 4) {
            HStack(spacing: 0) {
              ForEach(["일","월","화","수","목","금","토"], id: \.self) { label in
                Text(label).foregroundStyle(.secondary).frame(width: 21)
              }
            }
            ForEach(0..<6, id: \.self) { row in
              HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { column in
                  let day = month.cells[row * 7 + column]
                  Text(day == 0 ? "" : String(day))
                    .foregroundStyle(day == month.today ? (scheme == .dark ? Color.black : Color.white) : Color.primary)
                    .frame(width: 21, height: 17)
                    .background {
                      if day == month.today { Circle().fill(accent) }
                    }
                }
              }
            }
          }.font(.system(size: 11, weight: .medium, design: .rounded))
          Divider()
          VStack(alignment: .leading, spacing: 7) {
            group("오늘 일정", "today", agenda.events)
            Divider()
            group("할 일", "reminders", agenda.tasks)
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
      }.buttonStyle(.plain).padding(14).frame(width: 390, height: 210)
        .plannerGlass(radius: 18)
    }
  }

  private func group(_ title: String, _ destination: String, _ rows: [WidgetAgenda.Row]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Button(title + " ↗") { select(destination, nil) }
        .font(.caption.bold()).foregroundStyle(accent)
      if rows.isEmpty { Text("없음").foregroundStyle(.secondary) }
      ForEach(Array(rows.prefix(2))) { row in
        Button { select("item", row.id) } label: {
          HStack(spacing: 5) {
            if let time = row.time {
              Text(time, style: .time).foregroundStyle(.secondary).monospacedDigit()
            }
            Text(row.title).lineLimit(1)
          }
        }
      }
    }.font(.caption)
  }
}

@MainActor extension DesktopApp {
  @objc func toggleAgenda() {
    if agendaPanel?.isVisible == true {
      agendaPanel?.orderOut(nil)
      if !probe { UserDefaults.standard.set(false, forKey: "showDesktopAgenda") }
      return
    }
    if agendaPanel == nil {
      let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 390, height: 210),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.title = "Winter Planner · Today"
      panel.hidesOnDeactivate = false
      panel.isFloatingPanel = false
      panel.level = .normal
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.isMovableByWindowBackground = true
      panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
      panel.contentView = NSHostingView(rootView: DesktopAgenda(
        apple: apple, store: store,
        select: { [weak self] in self?.showDestination($0, itemID: $1) },
        close: { [weak self] in self?.toggleAgenda() }).plannerTheme())
      if let screen = window.screen ?? NSScreen.main {
        panel.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.maxX - 410, y: screen.visibleFrame.maxY - 20))
      }
      if !probe { panel.setFrameAutosaveName("WinterPlanner.Agenda") }
      agendaPanel = panel
    }
    agendaPanel?.orderFrontRegardless()
    if !probe { UserDefaults.standard.set(true, forKey: "showDesktopAgenda") }
  }
}

private final class MonthPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

// The panel can use the whole screen even when the widget gallery stops at Large.
private struct DesktopMonth: View {
  @Environment(\.plannerAccent) private var accent
  @Environment(\.colorScheme) private var scheme
  @ObservedObject var store: Store
  @ObservedObject var apple: AppleCalendar
  let show: (Date) -> Void
  let close: () -> Void
  let open: (Sheet) -> Void
  let select: (Date) -> Void
  let fillScreen: () -> Void
  let standardSize: () -> Void
  @AppStorage("desktop") private var desktop = false
  @AppStorage("monthMode") private var mode = "follow"
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @AppStorage("monthOpacity") private var opacity = 1.0
  @AppStorage("monthLocked") private var locked = false
  @AppStorage("monthBorderless") private var borderless = false
  private var pinned: Bool { mode == "pinned" || (mode == "follow" && desktop) }
  @AppStorage("monthPass") private var clickThrough = false
  @LocalState private var focus: Date? = nil
  private let weekdays = ["일", "월", "화", "수", "목", "금", "토"]

  var body: some View {
    TimelineView(.everyMinute) { clock in
      let date = focus ?? clock.date
      let month = PlannerMonth(date)
      let grid = WidgetMonth.make(apple.visible(store.data.entries), around: date, forPanel: true, external: apple.events).first
      let weeks = (month.cells.lastIndex(where: { $0 > 0 }) ?? 41) / 7 + 1
      let current = Dates.local.isDate(date, equalTo: clock.date, toGranularity: .month)
      let today = current ? Dates.local.component(.day, from: clock.date) : 0
      VStack(spacing: 8) {
        HStack(spacing: 12) {
          Text("\(month.month)월").rollingNumber(Double(month.year * 12 + month.month)).font(.system(size: 26, weight: .bold, design: .rounded))
          Text(String(month.year)).rollingNumber(Double(month.year)).font(.title3).foregroundStyle(.secondary)
          Spacer()
          Button {
            if !pinned { clickThrough = false }
            mode = pinned ? "normal" : "pinned"
          } label: {
            Image(systemName: pinned ? "pin.fill" : "pin")
          }
          .accessibilityLabel(pinned ? "바탕화면 고정 해제" : "바탕화면에 고정하고 클릭 허용")
          .help(pinned ? "바탕화면 고정 해제" : "바탕화면에 고정하고 클릭 허용")
          if borderless {
            Button(action: close) { Image(systemName: "xmark.circle") }.help("큰 달력 닫기")
          }
          Menu {
            Button("일정 검색…") { open(.library(false)) }
            Button("휴지통…") { open(.library(true)) }
          } label: { Image(systemName: "magnifyingglass") }.fixedSize().help("검색 및 휴지통")
          Button { locked.toggle() } label: {
            Image(systemName: locked ? "lock.fill" : "lock.open")
          }.help("위치와 크기 잠금")
          Menu("크기") {
            Button("화면 채우기", action: fillScreen)
            Button("기본 크기", action: standardSize)
          }.fixedSize().disabled(locked)
          Label("일정", systemImage: "circle.fill").foregroundStyle(accent)
          Label("할 일", systemImage: "square").foregroundStyle(.orange)
          Divider().frame(height: 16)
          HStack(spacing: 10) {
            Button { step(-1, from: date) } label: { Image(systemName: "chevron.left") }.help("이전 달")
            Button("오늘") { focus = nil }
            Button { step(1, from: date) } label: { Image(systemName: "chevron.right") }.help("다음 달")
          }.buttonStyle(.plain).padding(.horizontal, 10).padding(.vertical, 6).plannerGlass()
        }.font(.callout)
        HStack(spacing: 0) {
          ForEach(weekdays.indices, id: \.self) { column in
            Text(weekdays[column]).font(.caption.bold()).foregroundStyle(weekdayColor(column))
              .padding(.leading, 8).frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        calendarGrid(month: month, grid: grid, weeks: weeks, today: today)
          .plannerArrival(month.year * 12 + month.month, style: .fade)
      }.padding(16)
        .background(Ink.paper.opacity(opaque ? 1 : opacity), in: Ink.panelShape)
        .onChange(of: Dates.local.dateInterval(of: .month, for: date)?.start, initial: true) { _, _ in
          show(date)
        }
    }
  }

  private func calendarGrid(month: PlannerMonth, grid: WidgetMonth?, weeks: Int, today: Int) -> some View {
    GeometryReader { area in
      let width = area.size.width / 7
      let height = area.size.height / CGFloat(weeks)
      let limit = min(8, max(1, Int((height - 31) / 20)))
      VStack(spacing: 0) {
        ForEach(0..<weeks, id: \.self) { week in
          HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { column in
              let number = month.cells[week * 7 + column]
              Group {
                if number > 0 {
                  let date = Dates.day(month.year, month.month, number)
                  Button { select(date) } label: {
                    cell(number, column, number == today, grid?.days[number], limit)
                  }.buttonStyle(.plain)
                    .contextMenu {
                      MonthActions(date: date, open: open)
                        .environmentObject(store).environmentObject(apple)
                    }
                } else {
                  Color.secondary.opacity(0.04)
                }
              }
              .frame(width: width, height: height)
              .overlay(Rectangle().strokeBorder(Ink.rule, lineWidth: 0.5))
            }
          }
        }
      }
    }
  }

  private func step(_ delta: Int, from date: Date) {
    let c = Dates.local
    guard let first = c.dateInterval(of: .month, for: date)?.start else { return }
    focus = c.date(byAdding: .month, value: delta, to: first)
  }

  private func weekdayColor(_ column: Int) -> Color {
    column == 0 ? .red : (column == 6 ? .blue : .primary)
  }

  private func cell(_ day: Int, _ column: Int, _ today: Bool, _ data: WidgetMonth.Day?, _ limit: Int) -> some View {
    let items = Array((data?.items ?? []).prefix(limit))
    let extra = (data?.count ?? 0) - items.count
    return VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(String(day)).font(.system(size: 13, weight: .semibold, design: .rounded))
          .foregroundStyle(today ? (scheme == .dark ? Color.black : Color.white) : weekdayColor(column))
          .frame(width: 27, height: 21)
          .background { if today { Capsule().fill(accent) } }
        Spacer(minLength: 0)
        if extra > 0 { Text("+\(extra)").font(.caption.bold()).foregroundStyle(.secondary) }
      }
      ForEach(items.indices, id: \.self) { index in
        let item = items[index]
        let color = item.task ? Color.orange : accent
        HStack(spacing: 4) {
          Image(systemName: item.task ? "square" : "circle.fill")
            .font(.system(size: 8)).foregroundStyle(color)
          Text(verbatim: item.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
        }.padding(.horizontal, 5).frame(maxWidth: .infinity, minHeight: 18, maxHeight: 18, alignment: .leading)
          .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
          .help(item.title)
      }
      Spacer(minLength: 0)
    }.padding(4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(today ? accent.opacity(0.06) : Color.clear)
      .contentShape(Rectangle()).clipped()
  }
}

@MainActor extension DesktopApp {
  private func sizeMonthPanel(fill: Bool) {
    guard let panel = monthPanel, let screen = panel.screen ?? NSScreen.main else { return }
    let bounds = screen.visibleFrame
    var frame = bounds
    if !fill {
      let standard = panel.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 1080, height: 720))
      frame.size.width = min(bounds.width, standard.width)
      frame.size.height = min(bounds.height, standard.height)
      frame.origin.x = bounds.midX - frame.width / 2
      frame.origin.y = bounds.midY - frame.height / 2
    }
    panel.setFrame(frame.integral, display: true, animate: true)
  }

  @objc func showMonthPanel() {
    if monthPanel == nil {
      let panel = MonthPanel(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 720),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
      panel.title = "Winter Planner · 월간 달력"
      panel.hidesOnDeactivate = false
      panel.isFloatingPanel = false
      panel.isReleasedWhenClosed = false
      panel.level = .normal
      panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
      panel.isOpaque = false
      panel.backgroundColor = .clear
      let view = CalendarHostingView(rootView: DesktopMonth(store: store, apple: apple,
        show: { [weak self] date in
          guard let self else { return }
          self.monthDate = date
          if self.monthPanel?.isVisible == true { self.apple.showMonth(date) }
        },
        close: { [weak panel] in panel?.close() },
        open: { [weak self] destination in self?.showDesktopEditor(destination) },
        select: { [weak self] date in self?.showCalendarDay(date) },
        fillScreen: { [weak self] in self?.sizeMonthPanel(fill: true) },
        standardSize: { [weak self] in self?.sizeMonthPanel(fill: false) }).plannerTheme())
      view.sizingOptions = []
      panel.contentView = view
      panel.contentMinSize = NSSize(width: 630, height: 460)
      panel.center()
      if !probe { panel.setFrameAutosaveName("WinterPlanner.Month") }
      if let screen = panel.screen ?? window.screen ?? NSScreen.main {
        let visible = screen.visibleFrame
        var frame = panel.frame
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        panel.setFrame(panel.constrainFrameRect(frame, to: screen), display: false)
      }
      NotificationCenter.default.publisher(for: NSWindow.willCloseNotification, object: panel)
        .sink { [weak self] _ in
          self?.apple.showMonth(nil)
          if self?.probe == false { UserDefaults.standard.set(false, forKey: "showDesktopMonth") }
        }.store(in: &observers)
      monthPanel = panel
      applyMode()
    }
    guard let panel = monthPanel else { return }
    if panel.isMiniaturized { panel.deminiaturize(nil) }
    if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }) {
      panel.center()
    }
    if !NSApp.isActive { NSApp.activate() }
    panel.makeKeyAndOrderFront(nil)
    apple.showMonth(monthDate)
    if !probe { UserDefaults.standard.set(true, forKey: "showDesktopMonth") }
  }
}

// The pinned calendar never owns an editor sheet. Only this editor
// participates in normal window stacking, including while a draft is open.
@MainActor extension DesktopApp {
  func showDesktopEditor(_ destination: Sheet) {
    if let existing = desktopEditor, existing.isVisible {
      if !NSApp.isActive { NSApp.activate() }
      existing.makeKeyAndOrderFront(nil)
      return
    }
    guard nav.sheet == nil, window.attachedSheet == nil else { return }
    let editor = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    editor.isReleasedWhenClosed = false
    editor.collectionBehavior = [.moveToActiveSpace, .managed]
    let close: () -> Void = { [weak self, weak editor] in
      editor?.close()
      if self?.desktopEditor === editor { self?.desktopEditor = nil }
    }
    switch destination {
    case .event, .newEvent, .occurrence: editor.title = "Winter Planner · 일정 편집"
    case .textbook: editor.title = "Winter Planner · 책 추가"
    case .library: editor.title = "Winter Planner · 일정 검색 및 휴지통"
    case .day: editor.title = "Winter Planner · 날짜별 일정"
    case .external, .externalMove: editor.title = "Winter Planner · Apple Calendar"
    case .goal, .newGoal: editor.title = "Winter Planner · Goal"
    case .project, .newProject: editor.title = "Winter Planner · Project"
    case .log, .newLog: editor.title = "Winter Planner · Time record"
    }
    let content = PlannerEditor(destination: destination, close: close, open: { [weak self] next in
      // Day and search lists can replace themselves. Other clicks must preserve a draft.
      close()
      self?.showDesktopEditor(next)
    }).environmentObject(store).environmentObject(apple)
    let host = NSHostingView(rootView: content.plannerTheme())
    editor.contentView = host
    editor.setContentSize(host.fittingSize)
    desktopEditor = editor
    apple.showDetail(destination.detailDate)
    editorClose = NotificationCenter.default.publisher(for: NSWindow.willCloseNotification, object: editor)
      .sink { [weak self, weak editor] _ in
        guard let self, self.desktopEditor === editor else { return }
        self.desktopEditor = nil
        self.apple.showDetail(nil)
        self.editorClose = nil
      }
    editor.center()
    if !NSApp.isActive { NSApp.activate() }
    editor.makeKeyAndOrderFront(nil)
  }
}
