import SwiftUI

struct ReminderList: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @EnvironmentObject var reminders: AppleReminders
  @LocalState private var showCompleted = false

  private var tasks: [Entry] {
    store.data.entries.filter {
      $0.isTask == true && $0.status != .cancelled && (showCompleted || $0.status != .completed)
    }.sorted { ($0.start ?? .distantFuture, $0.title) < ($1.start ?? .distantFuture, $1.title) }
  }

  var body: some View {
    VStack {
      HStack {
        sectionTitle("Reminders")
        Spacer()
        Toggle("Show completed", isOn: $showCompleted)
        addButton("Reminder") {
          var task = Entry()
          task.isTask = true
          task.status = .unscheduled
          nav.present(.newEvent(task))
        }
      }.padding()
      List {
        Section("Winter Planner") {
          if tasks.isEmpty { Text("No reminders to show.").foregroundStyle(.secondary) }
          ForEach(tasks) { item in
            HStack {
              Toggle("Completed", isOn: Binding(get: { item.status == .completed }, set: { value in
                var updated = item
                updated.setTaskCompleted(value)
                _ = store.save(updated, replacing: item)
              })).toggleStyle(.checkbox).labelsHidden()
              Button {
                nav.present(.event(item))
              } label: {
                HStack {
                  Text(item.title).strikethrough(item.status == .completed)
                  if item.frequency != .none { Text("Entire series").font(.caption) }
                  Spacer()
                  if let date = item.start {
                    Text(date.formatted(date: .abbreviated, time: item.allDay ? .omitted : .shortened))
                  }
                }.contentShape(Rectangle())
              }.buttonStyle(.plain)
            }
          }
        }
        if reminders.connected {
          Section("Apple Reminders · Read only") {
            if reminders.items.isEmpty { Text("No open reminders.").foregroundStyle(.secondary) }
            ForEach(reminders.items) { item in
              HStack {
                Text(item.title)
                Spacer()
                Text(item.list).foregroundStyle(.secondary)
                if let date = item.due { Text(date, style: .date) }
              }
            }
          }
        }
      }
    }.onAppear { reminders.refresh() }
  }
}
