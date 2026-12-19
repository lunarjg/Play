import EventKit
import SwiftUI

final class AppleReminders: ObservableObject {
  struct Row: Identifiable {
    let id: String
    let title: String
    let list: String
    let due: Date?
  }
  @Published private(set) var items: [Row] = []
  @Published private(set) var connected = false
  @Published private(set) var message = ""
  private let kit = EKEventStore()
  private var generation = 0
  private var observer: NSObjectProtocol?

  func start() {
    connected = UserDefaults.standard.bool(forKey: "remindersEnabled")
    observer = NotificationCenter.default.addObserver(
      forName: .EKEventStoreChanged, object: kit, queue: .main
    ) { [weak self] _ in self?.refresh() }
    refresh()
  }
  deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

  func connect() {
    kit.requestFullAccessToReminders { [weak self] granted, error in
      DispatchQueue.main.async {
        guard let self else { return }
        self.connected = granted
        UserDefaults.standard.set(granted, forKey: "remindersEnabled")
        self.message = granted ? "" : (error?.localizedDescription ?? "Allow Reminders in System Settings.")
        self.refresh()
      }
    }
  }
  func disconnect() {
    connected = false
    UserDefaults.standard.set(false, forKey: "remindersEnabled")
    message = ""
    refresh()
  }
  func refresh() {
    generation += 1
    let token = generation
    guard connected, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
      connected = false
      items = []
      return
    }
    let predicate = kit.predicateForIncompleteReminders(
      withDueDateStarting: nil, ending: nil, calendars: nil)
    kit.fetchReminders(matching: predicate) { [weak self] result in
      let rows = (result ?? []).map { reminder in
        Row(id: reminder.calendarItemIdentifier, title: reminder.title ?? "Untitled",
            list: reminder.calendar.title,
            due: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) })
      }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
      DispatchQueue.main.async {
        guard let self, token == self.generation else { return }
        self.items = rows
        self.message = result == nil ? "Could not load reminders." : ""
      }
    }
  }
}

struct ReminderSettings: View {
  @EnvironmentObject var reminders: AppleReminders
  var body: some View {
    Section("Apple Reminders") {
      if reminders.connected {
        Button("Disconnect Apple Reminders") { reminders.disconnect() }
      } else {
        Button("Connect Apple Reminders…") { reminders.connect() }
      }
      Text("Show incomplete reminders from all lists in Plans → Reminders. Read only.").font(.caption)
      if !reminders.message.isEmpty { Text(reminders.message).font(.caption) }
    }
  }
}
