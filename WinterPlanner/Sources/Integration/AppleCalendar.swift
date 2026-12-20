import EventKit
import SwiftUI

struct CalendarSource: Identifiable {
  let id: String, title: String
}
private struct AppleSnapshot {
  let event: EKEvent, initialModified: Date?
}
// Every EventKit object is owned by one queue. Only value snapshots reach SwiftUI.
final class AppleCalendar: ObservableObject {
  @Published private(set) var sources: [CalendarSource] = []
  @Published private(set) var events: [Occurrence] = []
  @Published private(set) var selected = Set<String>()
  @Published private(set) var connected = false
  @Published var message = ""
  private let worker = DispatchQueue(label: "WinterPlanner.EventKit", qos: .userInitiated)
  private let kit = EKEventStore()
  private var snapshots: [String: AppleSnapshot] = [:]
  private var generation = 0
  private var range: DateInterval?
  private var monthRange: DateInterval?
  func showMonth(_ date: Date?) {
    let next = date.flatMap { Dates.local.dateInterval(of: .month, for: $0) }
    guard monthRange != next else { return }
    monthRange = next
    if connected { refresh() }
  }
  private var detailRange: DateInterval?
  func showDetail(_ date: Date?) {
    let next = date.flatMap { Dates.local.dateInterval(of: .day, for: $0) }
    guard detailRange != next else { return }
    detailRange = next
    if connected { refresh() }
  }
  private var observer: NSObjectProtocol?
  private let defaults: UserDefaults
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    selected = Set(defaults.stringArray(forKey: "appleCalendarIDs") ?? [])
    connected =
      defaults.bool(forKey: "appleEnabled")
      && EKEventStore.authorizationStatus(for: .event) == .fullAccess
    observer = NotificationCenter.default.addObserver(
      forName: .EKEventStoreChanged, object: kit, queue: .main
    ) { [weak self] _ in self?.refresh() }
  }
  deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
  func connect() {
    kit.requestFullAccessToEvents { [weak self] ok, error in
      DispatchQueue.main.async {
        guard let self else { return }
        self.connected = ok
        self.defaults.set(ok, forKey: "appleEnabled")
        self.message =
          ok
          ? "Choose calendars to display."
          : error?.localizedDescription
            ?? "Calendar access was declined. Review Calendar access in System Settings."
        self.refresh()
      }
    }
  }
  func disconnect() {
    connected = false
    defaults.set(false, forKey: "appleEnabled")
    defaults.set(false, forKey: "appleWrite")
    selected.removeAll()
    defaults.removeObject(forKey: "appleCalendarIDs")
    message = ""
    refresh()
  }
  func toggle(_ id: String) {
    if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    defaults.set(Array(selected), forKey: "appleCalendarIDs")
    refresh()
  }
  func show(_ date: Date, weekly: Bool) {
    let w = Dates.weeks(date, weekly: weekly)
    let new = DateInterval(start: w[0], end: Dates.add(7, to: w.last!))
    if range != new {
      range = new
      refresh()
    }
  }
  func refresh() {
    generation += 1
    let token = generation
    let chosen = selected
    let periods = Set([range, detailRange, monthRange].compactMap { $0 })
    guard connected && EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
      connected = false
      sources = []
      events = []
      worker.async { self.snapshots = [:] }
      return
    }
    worker.async {
      let available = self.kit.calendars(for: .event)
      let sources = available.map { CalendarSource(id: $0.calendarIdentifier, title: $0.title) }
        .sorted { $0.title < $1.title }
      let calendars = available.filter { chosen.contains($0.calendarIdentifier) }
      var rows: [Occurrence] = []
      var lookup: [String: AppleSnapshot] = [:]
      for period in periods where !calendars.isEmpty {
        let predicate = self.kit.predicateForEvents(
          withStart: period.start, end: period.end, calendars: calendars)
        for raw in self.kit.events(matching: predicate) {
          guard let start = raw.startDate, let end = raw.endDate, end >= start else { continue }
          let key =
            raw.calendar.calendarIdentifier + "|" + raw.calendarItemIdentifier + "|"
            + String((raw.occurrenceDate ?? start).timeIntervalSinceReferenceDate)
          guard lookup[key] == nil else { continue }
          var e = Entry()
          e.title = String((raw.title ?? "Untitled event").prefix(500))
          e.notes = String((raw.notes ?? "").prefix(100000))
          e.zone = (raw.timeZone ?? .current).identifier
          e.allDay = raw.isAllDay
          if let cg = raw.calendar.cgColor, let color = NSColor(cgColor: cg)?.usingColorSpace(.sRGB)
          {
            e.color = String(
              format: "%02X%02X%02X", Int(round(color.redComponent * 255)).clampedByte,
              Int(round(color.greenComponent * 255)).clampedByte,
              Int(round(color.blueComponent * 255)).clampedByte)
          }
          if e.allDay {
            let source = Dates.calendar(raw.timeZone ?? .current)
            e.start = Dates.civil(start, from: source, to: Dates.local)
            e.end = max(
              e.start!, Dates.add(-1, to: Dates.civil(end, from: source, to: Dates.local)))
          } else {
            e.start = start
            e.end = end
          }
          if raw.status == .canceled { e.status = .cancelled }
          if raw.status == .tentative { e.status = .tentative }
          rows.append(Occurrence(item: e, start: e.start!, end: e.end!, externalID: key))
          lookup[key] = AppleSnapshot(event: raw, initialModified: raw.lastModifiedDate)
        }
      }
      self.snapshots = lookup
      DispatchQueue.main.async {
        guard self.generation == token else { return }
        self.sources = sources
        self.events = rows
      }
    }
  }
  // Window checks only: show synthetic rows without EventKit access.
  func showForChecks(_ rows: [Occurrence]) { events = rows }
  func rename(
    _ o: Occurrence, title: String, notes: String, completion: @escaping (String?) -> Void
  ) {
    guard connected, defaults.bool(forKey: "appleWrite"), let key = o.externalID,
      selected.contains(where: { key.hasPrefix($0 + "|") }),
      !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 500,
      notes.count <= 100000
    else {
      completion("Enable Apple event editing and check the title and notes.")
      return
    }
    worker.async {
      do {
        guard self.defaults.bool(forKey: "appleWrite"),
          EKEventStore.authorizationStatus(for: .event) == .fullAccess,
          let snapshot = self.snapshots[key], snapshot.event.calendar.allowsContentModifications,
          snapshot.event.refresh(), snapshot.event.lastModifiedDate == snapshot.initialModified,
          snapshot.event.title == o.item.title, (snapshot.event.notes ?? "") == o.item.notes
        else {
          throw PlannerError("The calendar is read-only or this event changed. Reopen its details.")
        }
        let e = snapshot.event
        e.title = title
        e.notes = notes
        do { try self.kit.save(e, span: .thisEvent, commit: true) } catch {
          self.kit.reset()
          throw error
        }
        DispatchQueue.main.async {
          self.refresh()
          completion(nil)
        }
      } catch { DispatchQueue.main.async { completion(error.localizedDescription) } }
    }
  }
}
extension Int { fileprivate var clampedByte: Int { Swift.min(255, Swift.max(0, self)) } }
struct AppleSettings: View {
  @EnvironmentObject var apple: AppleCalendar
  @AppStorage("appleWrite") var write = false
  var body: some View {
    Section("Apple Calendar") {
      if apple.connected {
        ForEach(apple.sources) { s in
          Toggle(
            s.title,
            isOn: Binding(get: { apple.selected.contains(s.id) }, set: { _ in apple.toggle(s.id) }))
        }
        Toggle("Allow editing Apple event titles and notes", isOn: $write)
        Button("Disconnect calendars") { apple.disconnect() }
      } else {
        Button("Connect Apple Calendar…") { apple.connect() }
      }
      Text(
        apple.message.isEmpty
          ? "Reading requires macOS Full Access. Selected calendars are displayed read-only until you enable editing."
          : apple.message
      ).font(.caption)
    }
  }
}
struct AppleDetails: View {
  @EnvironmentObject var apple: AppleCalendar
  let dismiss: () -> Void
  let o: Occurrence
  @LocalState var title: String
  @LocalState var notes: String
  @LocalState private var error = ""
  @AppStorage("appleWrite") var write = false
  init(o: Occurrence, dismiss: @escaping () -> Void) {
    self.dismiss = dismiss
    self.o = o
    _title = LocalState(initialValue: o.item.title)
    _notes = LocalState(initialValue: o.item.notes)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label("Apple Calendar", systemImage: "calendar").foregroundStyle(Ink.green)
      if write {
        TextField("Title", text: $title)
        TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...8)
      } else {
        sectionTitle(title)
        Text(notes).textSelection(.enabled)
      }
      Text(
        o.start.formatted(date: .abbreviated, time: o.item.allDay ? .omitted : .shortened) + " – "
          + o.end.formatted(date: .abbreviated, time: o.item.allDay ? .omitted : .shortened)
      ).foregroundStyle(.secondary)
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("Close") { dismiss() }
        if write {
          Button("Save this occurrence") {
            apple.rename(o, title: title, notes: notes) { message in
              if let message { error = message } else { dismiss() }
            }
          }
        }
      }
    }.padding(22).frame(width: 470)
  }
}
