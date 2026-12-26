import SwiftUI

struct Root: View {
  let updater: SoftwareUpdate
  let hostWindow: () -> NSWindow?
  let closeSettings: () -> Void
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject var apple: AppleCalendar
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @AppStorage(Dates.sundayKey) private var sundayFirst = false
  @AppStorage("opacity") var opacity = 0.98
  var motion = PlannerMotion()
  @LocalState private var tray = false
  var body: some View {
    VStack(spacing: 0) {
      PlannerToolbar()
      VStack(spacing: 0) {
        switch nav.page {
        case .calendar:
          CalendarView(external: apple.events)
        case .today: TodayView()
        case .plans: PlanList()
        case .goals: GoalsView()
        case .projects: ProjectsView()
        case .focus: FocusView()
        case .stats: StatisticsView()
        }
      }.plannerArrival(Page.allCases.firstIndex(of: nav.page) ?? 0, style: nav.page == .calendar ? .immediate : .horizontal)
      Divider()
      HStack {
        PeriodFooter()
        TrashTarget(lift: nav.lift)
        Button(action: nav.undoEntry) {
          Label("실행 취소", systemImage: "arrow.uturn.backward")
        }.disabled(store.undoTitle == nil).help(store.undoTitle ?? "취소할 일정 변경이 없습니다")
        Spacer()
        if nav.page == .calendar && nav.calendarMode != 2 {
          Button {
            withAnimation(motion.settle) { tray.toggle() }
          } label: {
            Label("미정 계획", systemImage: "tray")
          }.buttonStyle(.plain)
        }
      }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 29)
      if tray && nav.page == .calendar && nav.calendarMode != 2 {
        ScrollView(.horizontal) {
          HStack {
            ForEach(store.data.entries.filter { $0.status == .unscheduled }) { e in
              Text(e.title).foregroundStyle(accent).padding(.horizontal, 9).padding(.vertical, 4)
                .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle()).onTapGesture { nav.present(.event(e)) }
                .modifier(MoveEntry(entry: e))
                .contextMenu { EventActions(item: e, open: nav.present) }
                .accessibilityAddTraits(.isButton)
            }
            if !store.data.entries.contains(where: { $0.status == .unscheduled }) {
              Text("No unscheduled plans").foregroundStyle(.secondary)
            }
          }.padding(8)
        }.frame(height: 45).transition(motion.reveal)
      }
    }.frame(minWidth: 810, minHeight: 490)
      .background(Ink.paper.opacity(opaque ? 1 : opacity), in: Ink.panelShape)
      .overlay {
        DragPreview(lift: nav.lift).allowsHitTesting(false).accessibilityHidden(true)
      }
      .disabled(nav.inlineSettings)
      .allowsHitTesting(!nav.inlineSettings)
      .accessibilityHidden(nav.inlineSettings)
      .overlay {
        if nav.inlineSettings {
          GeometryReader { geometry in
            ZStack {
              Color.black.opacity(0.28).onTapGesture { closeSettings() }
              SettingsView(updater: updater, hostWindow: hostWindow, closeWindow: closeSettings,
                contentHeight: min(520, geometry.size.height - 24))
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.22), radius: 16, y: 4)
            }.clipShape(Ink.panelShape)
          }
        }
      }
      .coordinateSpace(name: "planner")
      .onChange(of: nav.page) { _, _ in nav.lift.card = nil; nav.lift.trashHint = nil; nav.dragDay = nil }
      .onChange(of: nav.calendarMode) { _, _ in nav.lift.card = nil; nav.lift.trashHint = nil; nav.dragDay = nil }
      .onChange(of: nav.page, initial: true) { _, page in
        if page != .today { apple.show(nav.date, weekly: nav.weekly) }
      }
      .onChange(of: nav.date) { _, v in
        if nav.page != .today { apple.show(v, weekly: nav.weekly) }
      }
      .onChange(of: sundayFirst) { _, _ in
        let today = nav.page == .today
        apple.show(today ? Date() : nav.date, weekly: today || nav.weekly)
      }
      .onChange(of: nav.weekly) { _, v in
        if nav.page != .today { apple.show(nav.date, weekly: v) }
      }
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
private struct TrashTarget: View {
  @EnvironmentObject var nav: Navigation
  @EnvironmentObject var store: Store
  @ObservedObject var lift: CalendarLift
  var motion = PlannerMotion()

  var body: some View {
    let active = lift.trashHint != nil
    let allowed = lift.trashHint?.allowed == true
    let tint = allowed ? Color.red : Color.secondary
    Button { nav.present(.library(true)) } label: {
      Label("휴지통", systemImage: active ? (allowed ? "trash.fill" : "nosign") : "trash")
        .font(.caption.weight(.medium))
        .frame(width: 76, height: 25)
        .foregroundStyle(active && allowed ? Color.white : tint)
        .background(active && allowed ? Color.red : tint.opacity(active ? 0.18 : 0.08), in: Capsule())
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .help("일정을 여기로 끌어다 놓거나 클릭해 휴지통을 여세요.")
      .animation(motion.quick, value: active)
      .background {
        GeometryReader { proxy in
          Color.clear.onChange(of: proxy.frame(in: .named("planner")), initial: true) { _, frame in
            nav.trashFrame = frame
          }
        }
      }
      .confirmationDialog("반복 일정을 어떻게 처리할까요?",
        isPresented: Binding(get: { nav.trashSeries != nil }, set: { if !$0 { nav.trashSeries = nil } }),
        titleVisibility: .visible, presenting: nav.trashSeries
      ) { event in
        Button("이번 회차만 제외", role: .destructive) { _ = store.changeOccurrence(event, to: nil) }
        Button("반복 전체를 휴지통으로 이동", role: .destructive) { store.delete(event.item) }
        Button("취소", role: .cancel) {}
      } message: { event in
        Text(event.item.title + " · " + event.start.formatted(date: .abbreviated, time: .omitted))
      }
  }
}

struct PlanList: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  var body: some View {
    VStack(spacing: 0) {
      Picker("Plans", selection: $nav.showReminders) {
        Text("날짜 미정").tag(false)
        Text("미리 알림").tag(true)
      }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 320).padding(.top, 12)
      VStack(spacing: 0) {
        if nav.showReminders {
          ReminderList()
        } else {
          unscheduled
        }
      }.plannerArrival(nav.showReminders ? 1 : 0, style: .horizontal)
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
          }.buttonStyle(.plain).modifier(MoveEntry(entry: e))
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
    case .externalMove(let move): ExternalMoveEditor(move: move, close: close, open: open)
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
