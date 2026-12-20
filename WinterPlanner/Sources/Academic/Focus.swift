import SwiftUI

struct FocusView: View {
  @EnvironmentObject var store: Store
  @LocalState private var project: UUID?
  @LocalState private var entry: UUID?
  @EnvironmentObject var nav: Navigation
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        sectionTitle("Focus")
        Spacer()
        addButton("Time record") {
          nav.present(.newLog(WorkLog(seconds: 1800, projectID: project, entryID: entry)))
        }
      }
      if let t = store.data.clock {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
          let seconds = Int(
            (t.elapsed ?? 0) + max(0, t.started.map { tick.date.timeIntervalSince($0) } ?? 0))
          Text(String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60))
            .font(.system(size: 46, weight: .regular, design: .rounded)).monospacedDigit()
        }
        Text(
          store.data.entries.first { $0.id == t.entryID }?.title ?? store.data.projects.first {
            $0.id == t.projectID
          }?.title ?? "General focus")
        HStack {
          Button(t.started == nil ? "Resume" : "Pause") { store.pauseResume() }
          Button("Finish session") { store.stop() }
        }
      } else {
        HStack {
          ProjectPicker(selected: $project)
          Picker("Event", selection: $entry) {
            Text("None").tag(nil as UUID?)
            ForEach(store.data.entries.filter { project == nil || $0.projectID == project }) {
              Text($0.title).tag(Optional($0.id))
            }
          }
          Button("Start focus") {
            let p = store.data.entries.first { $0.id == entry }?.projectID ?? project
            store.start(project: p, entry: entry)
          }.buttonStyle(.borderedProminent)
        }.onChange(of: project) { _, _ in entry = nil }
      }
      Divider()
      Text("Time records").font(.headline)
      List(store.data.logs.sorted { $0.date > $1.date }) { l in
        Button {
          nav.present(.log(l))
        } label: {
          HStack {
            Text(l.date.formatted(date: .abbreviated, time: .shortened))
            Text(store.data.projects.first { $0.id == l.projectID }?.title ?? "General")
              .foregroundStyle(.secondary)
            Spacer()
            Text(duration(l.seconds)).monospacedDigit()
          }
        }.buttonStyle(.plain)
      }
    }.padding(20)
  }
}
struct ProjectPicker: View {
  @EnvironmentObject var store: Store
  @Binding var selected: UUID?
  var body: some View {
    Picker("Project", selection: $selected) {
      Text("General").tag(nil as UUID?)
      ForEach(store.data.projects) { Text($0.title).tag(Optional($0.id)) }
    }
  }
}
struct LogEditor: View {
  @EnvironmentObject var store: Store
  let dismiss: () -> Void
  @LocalState var log: WorkLog
  let original: WorkLog?
  @LocalState private var warning = ""
  var body: some View {
    VStack(alignment: .leading) {
      sectionTitle("Time record")
      Form {
        DatePicker("Date", selection: $log.date)
        TextField(
          "Minutes", value: Binding(get: { log.seconds / 60 }, set: { log.seconds = $0 * 60 }),
          format: .number)
        ProjectPicker(selected: $log.projectID)
        Picker("Event", selection: $log.entryID) {
          Text("None").tag(nil as UUID?)
          ForEach(store.data.entries) { Text($0.title).tag(Optional($0.id)) }
        }
        .onChange(of: log.entryID) { _, id in
          if let p = store.data.entries.first(where: { $0.id == id })?.projectID {
            log.projectID = p
          }
        }
      }
      Text(warning).foregroundStyle(.red)
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }
        Button("Save") {
          let ok = store.change { a in
            guard a.logs.first(where: { $0.id == log.id }) == original else {
              throw PlannerError("기록이 변경되었거나 삭제되었습니다. 다시 열어 주세요.")
            }
            if let i = a.logs.firstIndex(where: { $0.id == log.id }) {
              a.logs[i] = log
            } else {
              a.logs.append(log)
            }
          }
          if ok {
            dismiss()
          } else {
            warning = store.message ?? "Save failed"
            store.message = nil
          }
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 460)
  }
}
