import AppKit
import EventKit
import SwiftUI

@MainActor final class AppleReminders: NSObject, ObservableObject, NSWindowDelegate {
  struct Row: Identifiable, Equatable {
    let id: String
    let title: String
    let list: String
    let listID: String
    let deadline: DateComponents?
    let completed: Bool
    let recurring: Bool
    let hasAlarms: Bool
    let writable: Bool
    let modified: Date?
    var due: Date? { TaskBucket.deadline(deadline) }

    init?(_ reminder: EKReminder) {
      guard let calendar = reminder.calendar else { return nil }
      id = reminder.calendarItemIdentifier
      title = reminder.title ?? ""
      list = calendar.title
      listID = calendar.calendarIdentifier
      deadline = reminder.dueDateComponents
      completed = reminder.isCompleted
      recurring = reminder.hasRecurrenceRules
      hasAlarms = reminder.hasAlarms
      writable = calendar.allowsContentModifications
      modified = reminder.lastModifiedDate
    }
  }

  struct Destination: Identifiable {
    let id: String
    let title: String
  }

  @Published private var fetched: [Row] = []
  @Published private(set) var allLists: [Destination] = []
  @Published private(set) var hiddenLists = Set(UserDefaults.standard.stringArray(
    forKey: "hiddenReminderLists") ?? [])
  var items: [Row] { fetched.filter { !hiddenLists.contains($0.listID) } }
  func setVisible(_ id: String, _ visible: Bool) {
    if visible { hiddenLists.remove(id) } else { hiddenLists.insert(id) }
    UserDefaults.standard.set(hiddenLists.sorted(), forKey: "hiddenReminderLists")
  }
  @Published private(set) var connected = false
  @Published private(set) var message = ""
  @Published private var writableLists: [Destination] = []
  var lists: [Destination] { writableLists.filter { !hiddenLists.contains($0.id) } }
  @Published private(set) var loading = false
  @Published private(set) var allowWrites = false
  private let kit = EKEventStore()
  private var generation = 0
  private var authorizationRequest = 0
  private var includeCompleted = false
  private var observer: NSObjectProtocol?
  var desktopContext: () -> Bool = { false }
  private var editor: NSWindow?
  var editing: Bool { editor?.isVisible == true }

  func start() {
    connected = UserDefaults.standard.bool(forKey: "remindersEnabled")
    observer = NotificationCenter.default.addObserver(
      forName: .EKEventStoreChanged, object: kit, queue: .main
    ) { [weak self] _ in Task { @MainActor in self?.refresh() } }
    refresh()
  }
  deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

  func connect() {
    authorizationRequest += 1
    let token = authorizationRequest
    kit.requestFullAccessToReminders { [weak self] granted, error in
      DispatchQueue.main.async {
        guard let self, token == self.authorizationRequest else { return }
        self.connected = granted
        UserDefaults.standard.set(granted, forKey: "remindersEnabled")
        self.message = granted ? "" : (error?.localizedDescription ?? "Allow Reminders in System Settings.")
        self.refresh()
      }
    }
  }

  func setWrites(_ enabled: Bool) {
    allowWrites = enabled && connected
    if !allowWrites { editor?.close() }
  }

  func disconnect() {
    authorizationRequest += 1
    connected = false
    UserDefaults.standard.set(false, forKey: "remindersEnabled")
    message = ""
    refresh()
  }

  func showCompleted(_ enabled: Bool) {
    includeCompleted = enabled
    refresh()
  }

  func refresh() {
    generation += 1
    let token = generation
    guard connected, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
      if connected { message = "Allow Reminders in System Settings." }
      connected = false
      setWrites(false)
      fetched = []
      allLists = []
      writableLists = []
      loading = false
      return
    }
    let calendars = kit.calendars(for: .reminder)
    allLists = calendars.map {
      Destination(id: $0.calendarIdentifier, title: "\($0.title) · \($0.source?.title ?? "")")
    }
    let writable = Set(calendars.filter(\.allowsContentModifications).map(\.calendarIdentifier))
    writableLists = allLists.filter { writable.contains($0.id) }
    loading = true
    let predicate = includeCompleted ? kit.predicateForReminders(in: nil)
      : kit.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
    kit.fetchReminders(matching: predicate) { [weak self] result in
      let rows = (result ?? []).compactMap(Row.init).sorted {
        ($0.due ?? .distantFuture, $0.title) < ($1.due ?? .distantFuture, $1.title)
      }
      DispatchQueue.main.async {
        guard let self, token == self.generation else { return }
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
          self.refresh()
          return
        }
        self.loading = false
        self.fetched = rows
        self.message = result == nil ? "Could not load reminders." : ""
      }
    }
  }

  func edit(store: Store, row: Row? = nil, copy: Entry? = nil) {
    guard allowWrites else { return }
    let desktop = desktopContext()
    if let editor { PlannerPanel.present(editor, desktop: desktop); return }
    let window = PlannerPanel.auxiliary(width: 460, height: 420, resizable: true)
    window.isReleasedWhenClosed = false
    window.title = "Apple Reminders"
    window.delegate = self
    editor = window
    window.contentView = NSHostingView(rootView: AppleReminderEditor(
      reminders: self, store: store, row: row, copy: copy, draft: Draft(row: row, copy: copy),
      close: { [weak window] in window?.close() }).plannerTheme())
    window.contentMinSize = NSSize(width: 460, height: 380)
    window.center()
    PlannerPanel.present(window, desktop: desktop)
  }

  func complete(_ row: Row, store: Store) -> String? {
    guard !editing, !loading, !row.completed, items.contains(row) else {
      return "미리 알림을 새로 고친 뒤 다시 시도하세요."
    }
    var draft = Draft(row: row, copy: nil)
    draft.completed = true
    return save(draft, row: row, copy: nil, store: store)
  }

  func windowWillClose(_ notification: Notification) { editor = nil }

  struct Draft {
    var title: String
    var listID = ""
    var date: Date
    var dated: Bool
    var timed: Bool
    var frequency = Frequency.none
    var completed: Bool

    init(row: Row?, copy: Entry?) {
      title = row?.title ?? copy?.title ?? ""
      let due = row?.due ?? copy?.start
      if let copy, copy.allDay, let start = copy.start {
        date = Dates.civil(start, from: Dates.calendar(TimeZone(identifier: copy.zone) ?? .current),
                           to: Dates.local)
      } else {
        date = due ?? Date()
      }
      dated = due != nil
      timed = row?.deadline?.hour != nil || copy?.allDay == false
      completed = row?.completed ?? false
    }

    func changedDeadline(from original: Draft) -> Bool {
      dated != original.dated || (dated && (timed != original.timed || date != original.date))
    }

    var rule: EKRecurrenceFrequency? {
      switch frequency {
      case .daily: return .daily
      case .weekly: return .weekly
      case .monthly: return .monthly
      case .yearly: return .yearly
      case .none: return nil
      }
    }

    var deadline: DateComponents? {
      guard dated else { return nil }
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = .current
      var parts = calendar.dateComponents([.year, .month, .day], from: date)
      parts.calendar = calendar
      if timed {
        parts.hour = calendar.component(.hour, from: date)
        parts.minute = calendar.component(.minute, from: date)
        parts.timeZone = .current
      }
      return parts
    }
  }

  func copied(_ item: Entry) -> Bool {
    UserDefaults.standard.bool(forKey: "appleReminderCopy.\(item.id.uuidString)")
  }

  // The editor keeps value snapshots only. Re-read through a fresh store before a single commit.
  fileprivate func save(_ draft: Draft, row: Row?, copy: Entry?, store: Store) -> String? {
    guard allowWrites, connected, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    else { return "Enable editing in Reminders settings." }
    let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { return "Enter a title." }
    if let copy {
      guard !copied(copy), store.data.entries.contains(copy) else {
        return "This task has changed or was already copied. Close and refresh."
      }
    }
    let writer = EKEventStore()
    let target: EKReminder
    if let row {
      guard !hiddenLists.contains(row.listID), row.writable, let current = writer.calendarItem(withIdentifier: row.id) as? EKReminder,
            Row(current) == row else {
        refresh()
        return "This item changed or is unavailable. Close and reopen it to review."
      }
      target = current
      let original = Draft(row: row, copy: nil)
      if draft.changedDeadline(from: original) {
        guard !row.recurring, !current.hasAlarms else {
          return "Edit dates for repeating reminders or reminders with alerts in Apple Reminders."
        }
        if let start = current.startDateComponents, let deadline = draft.deadline {
          guard let from = (start.calendar ?? Dates.local).date(from: start),
                let until = deadline.date, until >= from else {
            return "Choose a deadline after the Apple reminder’s start or edit the dates in Reminders."
          }
        }
        target.dueDateComponents = draft.deadline
      }
      if draft.completed != row.completed {
        guard !row.recurring || !row.completed else { return "Reopen this series in Apple Reminders." }
        target.isCompleted = draft.completed
      }
    } else {
      guard lists.contains(where: { $0.id == draft.listID }),
            let list = writer.calendar(withIdentifier: draft.listID),
            list.allowsContentModifications, list.allowedEntityTypes.contains(.reminder)
      else { return "Choose a writable Apple Reminders list." }
      target = EKReminder(eventStore: writer)
      target.calendar = list
      target.dueDateComponents = draft.deadline
      if let rule = draft.rule {
        guard draft.dated else { return "Choose a first deadline for repeating reminders." }
        target.startDateComponents = draft.deadline
        target.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: rule, interval: 1, end: nil))
      }
    }
    if row?.title != draft.title { target.title = title }
    do {
      try writer.save(target, commit: true)
      if let copy { UserDefaults.standard.set(true, forKey: "appleReminderCopy.\(copy.id.uuidString)") }
      refresh()
      return nil
    } catch {
      return error.localizedDescription
    }
  }
}

private struct AppleReminderEditor: View {
  @ObservedObject var reminders: AppleReminders
  let store: Store
  let row: AppleReminders.Row?
  let copy: Entry?
  @LocalState var draft: AppleReminders.Draft
  let close: () -> Void
  @LocalState private var error = ""
  @LocalState private var saving = false

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if copy != nil {
        Text("Copy title and start date once. The original stays independent in Winter Planner.")
          .font(.callout)
      }
      TextField("Title", text: $draft.title)
      if let row {
        Text(row.list).foregroundStyle(.secondary)
        if row.recurring || row.hasAlarms {
          Text("Change deadlines for series or alerts in Apple Reminders.").font(.caption)
        }
        Toggle(row.recurring ? "Complete this occurrence" : "Completed", isOn: $draft.completed)
          .disabled(row.recurring && row.completed)
      } else {
        Picker("List", selection: $draft.listID) {
          Text("Choose list…").tag("")
          ForEach(reminders.lists) { Text($0.title).tag($0.id) }
        }
        Picker("Repeat", selection: $draft.frequency) {
          ForEach(Frequency.allCases) { Text($0.rawValue).tag($0) }
        }
      }
      Toggle("Deadline", isOn: $draft.dated).disabled(row?.recurring == true || row?.hasAlarms == true)
      if draft.dated {
        HStack {
          DatePicker("Due", selection: $draft.date,
                     displayedComponents: draft.timed ? [.date, .hourAndMinute] : [.date])
          Toggle("Time", isOn: $draft.timed)
        }.disabled(row?.recurring == true || row?.hasAlarms == true)
      }
      if !error.isEmpty {
        ScrollView { Text(error).foregroundStyle(.red).textSelection(.enabled) }.frame(height: 64)
      }
      HStack {
        Spacer()
        Button("Cancel", action: close).keyboardShortcut(.cancelAction)
        Button("Save to Apple Reminders") {
          guard !saving else { return }
          saving = true
          if let problem = reminders.save(draft, row: row, copy: copy, store: store) {
            error = problem
            saving = false
          } else { close() }
        }.keyboardShortcut(.defaultAction).disabled(saving || !reminders.allowWrites)
      }
    }.padding(20).frame(minWidth: 460, minHeight: 380)
  }
}

struct ReminderSettings: View {
  @EnvironmentObject var reminders: AppleReminders
  var body: some View {
    Section("Apple Reminders") {
      if reminders.connected {
        Toggle("Allow editing Apple Reminders until quit",
               isOn: Binding(get: { reminders.allowWrites }, set: reminders.setWrites))
        ForEach(reminders.allLists) { list in
          Toggle(list.title, isOn: Binding(
            get: { !reminders.hiddenLists.contains(list.id) },
            set: { reminders.setVisible(list.id, $0) }))
        }
        Button("Disconnect Apple Reminders") { reminders.disconnect() }
      } else {
        Button("Connect Apple Reminders…") { reminders.connect() }
      }
      Text("선택한 목록은 오늘과 계획에 표시됩니다. 표시 설정은 이 Mac에만 적용됩니다. 편집을 저장하면 Apple 원본이 변경됩니다.").font(.caption)
      if !reminders.message.isEmpty { Text(reminders.message).font(.caption) }
    }
  }
}
