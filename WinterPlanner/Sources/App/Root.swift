import SwiftUI

struct Root: View {
  @EnvironmentObject var apple: AppleCalendar
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @AppStorage("opacity") var opacity = 0.98
  @LocalState private var tray = false
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: "calendar").foregroundStyle(Ink.green).font(.title3.weight(.semibold))
        Text("Winter Planner").font(.system(size: 17, weight: .semibold, design: .serif))
        Divider().frame(height: 18).padding(.horizontal, 4)
        ForEach(Page.allCases, id: \.self) { p in
          Button(p.rawValue) { nav.page = p }
            .buttonStyle(.plain).font(
              .system(size: 13, weight: nav.page == p ? .semibold : .regular)
            )
            .padding(.horizontal, 6).padding(.vertical, 5)
            .background(
              nav.page == p ? Ink.green.opacity(0.12) : .clear,
              in: RoundedRectangle(cornerRadius: 5))
        }
        Spacer()
        addButton("New event") { nav.new(nav.date) }
        Button(action: nav.openSettings) {
          Image(systemName: "gearshape")
        }.buttonStyle(.plain).accessibilityLabel("Settings")
      }.padding(.horizontal, 18).padding(.vertical, 9)
      Divider()
      switch nav.page {
      case .calendar:
        CalendarView(external: apple.events)
      case .plans: PlanList()
      case .goals: GoalsView()
      case .projects: ProjectsView()
      case .focus: FocusView()
      case .stats: StatisticsView()
      }
      Divider()
      HStack {
        if store.data.winterLoaded { WinterProgress() }
        Button { nav.present(.library(false)) } label: {
          Label("검색", systemImage: "magnifyingglass")
        }.help("일정 검색 (⌘F)")
        Button { nav.present(.library(true)) } label: {
          Label("휴지통", systemImage: "trash")
        }
        Button(action: nav.undoEntry) {
          Label("실행 취소", systemImage: "arrow.uturn.backward")
        }.disabled(store.undoTitle == nil).help(store.undoTitle ?? "취소할 일정 변경이 없습니다")
        Spacer()
        if nav.page == .calendar && nav.calendarMode != 2 {
          Button {
            tray.toggle()
          } label: {
            Label("Plan shelf", systemImage: "tray")
          }.buttonStyle(.plain)
        }
      }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 29)
      if tray && nav.page == .calendar && nav.calendarMode != 2 {
        ScrollView(.horizontal) {
          HStack {
            ForEach(store.data.entries.filter { $0.status == .unscheduled }) { e in
              Text(e.title).foregroundStyle(Ink.green).padding(.horizontal, 9).padding(.vertical, 4)
                .background(Ink.green.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle()).onTapGesture { nav.present(.event(e)) }
                .modifier(MoveEntry(entry: e))
                .contextMenu { EventActions(item: e, open: nav.present) }
                .accessibilityAddTraits(.isButton)
            }
            if !store.data.entries.contains(where: { $0.status == .unscheduled }) {
              Text("No unscheduled plans").foregroundStyle(.secondary)
            }
          }.padding(8)
        }.frame(height: 45)
      }
    }.frame(minWidth: 810, minHeight: 490).background(Ink.paper.opacity(opacity)).tint(Ink.green)
      .coordinateSpace(name: "planner")
      .onChange(of: nav.date, initial: true) { _, v in apple.show(v, weekly: nav.weekly) }
      .onChange(of: nav.weekly) { _, v in apple.show(nav.date, weekly: v) }
      .sheet(item: nav.sheetBinding) { sheet in
        PlannerEditor(destination: sheet, close: nav.dismissSheet, open: nav.present)
      }.alert(
        "Winter Planner",
        isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })
      ) {
        Button("OK") { store.message = nil }
      } message: {
        Text(store.message ?? "")
      }
  }
}
struct WinterProgress: View {
  var body: some View {
    TimelineView(.periodic(from: .now, by: 1800)) { t in
      let elapsed = min(70, max(0, Dates.days(Winter.date(12, 21), t.date, in: Winter.cal)))
      HStack {
        Text("Winter break")
        ProgressView(value: Double(elapsed), total: 70).frame(width: 72)
        Text("\(70-elapsed)d remaining")
      }
    }
  }
}
struct PlanList: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  var body: some View {
    VStack(spacing: 0) {
      Picker("Plans", selection: $nav.showReminders) {
        Text("Unscheduled").tag(false)
        Text("Reminders").tag(true)
      }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 320).padding(.top, 12)
      if nav.showReminders {
        ReminderList()
      } else {
        unscheduled
      }
    }
  }
  private var unscheduled: some View {
    VStack(alignment: .leading) {
      HStack {
        sectionTitle("Unscheduled plans")
        Spacer()
        addButton("New plan") { nav.new() }
      }.padding()
      List {
        ForEach(store.data.entries.filter { $0.status == .unscheduled }) { e in
          Button {
            nav.present(.event(e))
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(e.title).font(.headline)
              Text(e.notes).foregroundStyle(.secondary)
            }
          }.buttonStyle(.plain).draggable(e.id.uuidString)
            .contextMenu { EventActions(item: e, open: nav.present) }
        }
      }.overlay {
        if !store.data.entries.contains(where: { $0.status == .unscheduled }) {
          ContentUnavailableView(
            "No unscheduled plans", systemImage: "tray",
            description: Text(
              "Add an idea here and schedule it later from the calendar’s plan shelf."))
        }
      }
    }
  }
}
// Use the same content for normal sheets and independent desktop windows.
struct PlannerEditor: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var apple: AppleCalendar
  let destination: Sheet
  let close: () -> Void
  let open: (Sheet) -> Void

  var body: some View {
    switch destination {
    case .textbook:
      TextbookPicker(catalog: Catalog.bundled, close: close) { choice in
        do {
          var draft = Project()
          try draft.apply(choice, catalog: Catalog.bundled)
          guard store.saveProject(draft, replacing: nil) else {
            let message = store.message
            store.message = nil
            return message ?? "책을 추가하지 못했습니다."
          }
          return nil
        } catch { return error.localizedDescription }
      }
    case .newEvent(let entry): EventEditor(e: entry, original: nil, finish: close)
    case .occurrence(let o):
      EventEditor(e: o.detached(), original: nil, finish: close, occurrence: o,
        openSeries: { open(.event(o.item)) })
    case .event(let entry): EventEditor(e: entry, original: entry, finish: close)
    case .library(let trash): EventLibrary(trash: trash, open: open, close: close)
    case .day(let date): DayList(date: date, external: apple.events, open: open, close: close)
    case .goal(let goal): GoalEditor(dismiss: close, goal: goal, original: goal)
    case .newGoal(let draft): GoalEditor(dismiss: close, goal: draft, original: nil)
    case .project(let project): ProjectEditor(dismiss: close, p: project, original: project)
    case .newProject(let draft): ProjectEditor(dismiss: close, p: draft, original: nil)
    case .external(let occurrence): AppleDetails(o: occurrence, dismiss: close)
    case .log(let log): LogEditor(dismiss: close, log: log, original: log)
    case .newLog(let draft): LogEditor(dismiss: close, log: draft, original: nil)
    }
  }
}

struct DayList: View {
  @EnvironmentObject var apple: AppleCalendar
  @EnvironmentObject var store: Store
  let date: Date
  let external: [Occurrence]
  let open: (Sheet) -> Void
  let close: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      sectionTitle(date.formatted(date: .abbreviated, time: .omitted))
      let items =
        (apple.visible(store.data.entries).flatMap {
          Layout.occurrences($0, from: date, to: Dates.add(1, to: date))
        }
        + external.filter {
          $0.start < Dates.add(1, to: date) && $0.lastDay(in: Dates.local) >= date
        }).sorted { $0.start < $1.start }
      List(items) { o in
        Button {
          open(.details(o))
        } label: {
          HStack {
            Text(o.item.allDay ? "All day" : o.start.formatted(date: .omitted, time: .shortened))
              .foregroundStyle(.secondary)
            Text(o.item.title)
          }
        }.buttonStyle(.plain)
          .contextMenu {
            EventActions(item: o.item, occurrence: o, open: open)
          }
      }
      HStack {
        addButton("일정 추가") {
          var draft = Entry()
          draft.start = Dates.local.startOfDay(for: date)
          draft.end = draft.start
          open(.newEvent(draft))
        }
        Spacer()
        Button("Done", action: close).keyboardShortcut(.cancelAction)
      }
    }.padding().frame(width: 450, height: 360)
  }
}
