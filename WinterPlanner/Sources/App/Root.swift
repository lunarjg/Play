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
        Button {
          nav.sheet = .settings
        } label: {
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
        Spacer()
        if nav.page == .calendar {
          Button {
            tray.toggle()
          } label: {
            Label("Plan shelf", systemImage: "tray")
          }.buttonStyle(.plain)
        }
      }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 29)
      if tray && nav.page == .calendar {
        ScrollView(.horizontal) {
          HStack {
            ForEach(store.data.entries.filter { $0.status == .unscheduled }) { e in
              Text(e.title).foregroundStyle(Ink.green).padding(.horizontal, 9).padding(.vertical, 4)
                .background(Ink.green.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle()).onTapGesture { nav.sheet = .event(e) }
                .modifier(MoveEntry(entry: e))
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
      .sheet(item: $nav.sheet) { sheet in
        switch sheet {
        case .event(let e): EventEditor(e: e)
        case .settings: SettingsView()
        case .day(let d): DayList(date: d, external: apple.events)
        case .goal(let g): GoalEditor(goal: g)
        case .project(let p): ProjectEditor(p: p)
        case .external(let o): AppleDetails(o: o)
        }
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
            nav.sheet = .event(e)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text(e.title).font(.headline)
              Text(e.notes).foregroundStyle(.secondary)
            }
          }.buttonStyle(.plain).draggable(e.id.uuidString)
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
struct DayList: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @Environment(\.dismiss) var dismiss
  let date: Date
  var external: [Occurrence] = []
  var pickEntry: ((Entry) -> Void)? = nil
  var closeWindow: (() -> Void)? = nil
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      sectionTitle(date.formatted(date: .abbreviated, time: .omitted))
      let items =
        (store.data.entries.flatMap {
          Layout.occurrences($0, from: date, to: Dates.add(1, to: date))
        }
        + external.filter {
          $0.start < Dates.add(1, to: date) && $0.lastDay(in: Dates.local) >= date
        }).sorted { $0.start < $1.start }
      List(items) { o in
        Button {
          if let pickEntry { pickEntry(o.item) }
          else { nav.sheet = o.externalID == nil ? .event(o.item) : .external(o) }
        } label: {
          HStack {
            Text(o.item.allDay ? "All day" : o.start.formatted(date: .omitted, time: .shortened))
              .foregroundStyle(.secondary)
            Text(o.item.title)
          }
        }.buttonStyle(.plain)
      }
      HStack {
        addButton("일정 추가") {
          if let pickEntry {
            var draft = Entry()
            draft.start = Dates.local.startOfDay(for: date)
            draft.end = draft.start
            pickEntry(draft)
          } else {
            nav.new(date)
          }
        }
        Spacer()
        Button("Done") {
          if let closeWindow { closeWindow() } else { dismiss() }
        }
      }
    }.padding().frame(width: 450, height: 360)
  }
}
