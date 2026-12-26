import EventKit
import SwiftUI

struct CalendarSource: Identifiable {
  let id: String, title: String
}
private struct AppleSnapshot {
  let event: EKEvent, initialModified: Date?
  let start: Date, end: Date, calendarID: String
  let displayedStart: Date, displayedEnd: Date
}
// Every EventKit object is owned by one queue. Only value snapshots reach SwiftUI.
final class AppleCalendar: ObservableObject {
  @Published private(set) var sources: [CalendarSource] = []
  @Published private var loaded: [Occurrence] = []
  @Published private(set) var hidden: [String: Date] = [:]
  @Published private(set) var hiddenLocal = Set<UUID>()
  var events: [Occurrence] {
    loaded.filter { hidden[$0.externalID ?? ""] == nil }
  }
  func visible(_ entries: [Entry]) -> [Entry] {
    hiddenLocal.isEmpty ? entries : entries.filter { !hiddenLocal.contains($0.id) }
  }
  func setLocalHidden(_ id: UUID, _ hide: Bool) {
    if hide { hiddenLocal.insert(id) } else { hiddenLocal.remove(id) }
    defaults.set(hiddenLocal.map { $0.uuidString }, forKey: "hiddenPlannerEntries")
  }
  // Persist only identifiers and dates. Never copy external titles or notes to the archive.
  func hide(_ o: Occurrence) {
    guard let key = o.externalID else { return }
    hidden[key] = o.start
    defaults.set(hidden, forKey: "hiddenCalendarOccurrences")
  }
  func restore(_ key: String) {
    hidden.removeValue(forKey: key)
    defaults.set(hidden, forKey: "hiddenCalendarOccurrences")
  }
  struct HiddenRow: Identifiable {
    let id: String
    let date: Date
    let event: Occurrence?
    var title: String { event?.item.title ?? "외부 일정" }
  }

  // Resolve titles only from the current snapshot. Older entries remain restorable by date.
  func hiddenRows(matching query: LibraryQuery) -> [HiddenRow] {
    guard !hidden.isEmpty else { return [] }
    var byID: [String: Occurrence] = [:]
    for event in loaded {
      if let key = event.externalID, hidden[key] != nil { byID[key] = event }
    }
    return hidden.compactMap { key, date -> HiddenRow? in
      let event = byID[key]
      let row = HiddenRow(id: key, date: event?.start ?? date, event: event)
      guard query.matches(title: row.title, notes: event?.item.notes ?? "",
                          source: event?.externalSource ?? "") else { return nil }
      return row
    }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
  }
  private static func identity(_ event: EKEvent) -> String? {
    guard let calendar = event.calendar, let start = event.startDate else { return nil }
    let id = String(calendar.calendarIdentifier.utf8.count) + ":" + calendar.calendarIdentifier + event.calendarItemIdentifier
    guard event.hasRecurrenceRules || event.isDetached else { return id + "|single" }
    return id + "|" + String((event.occurrenceDate ?? start).timeIntervalSinceReferenceDate)
  }
  @Published private(set) var selected = Set<String>()
  @Published private(set) var connected = false
  @Published var message = ""
  private let worker = DispatchQueue(label: "WinterPlanner.EventKit", qos: .userInitiated)
  private let kit = EKEventStore()
  private var snapshots: [String: AppleSnapshot] = [:]
  @Published private(set) var loading = false
  private var generation = 0
  private var request = 0
  func canImport(from first: Date, to end: Date) -> Bool {
    connected && !loading && range == DateInterval(start: first, end: end)
      && !selected.isEmpty && EKEventStore.authorizationStatus(for: .event) == .fullAccess
  }
  private var range: DateInterval?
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
    hidden = defaults.dictionary(forKey: "hiddenCalendarOccurrences") as? [String: Date] ?? [:]
    hiddenLocal = Set((defaults.stringArray(forKey: "hiddenPlannerEntries") ?? []).compactMap(UUID.init(uuidString:)))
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
    request += 1
    let token = request
    kit.requestFullAccessToEvents { [weak self] ok, error in
      DispatchQueue.main.async {
        guard let self, token == self.request else { return }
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
    request += 1
    connected = false
    defaults.set(false, forKey: "appleEnabled")
    defaults.set(false, forKey: "appleWrite")
    defaults.set(false, forKey: "externalDelete")
    defaults.set(false, forKey: "externalMove")
    selected.removeAll()
    defaults.removeObject(forKey: "appleCalendarIDs")
    message = ""
    refresh()
  }
  func toggle(_ id: String) {
    if selected.contains(id) {
      selected.remove(id)
      // A pending fetch must not leave the removed calendar available for copying.
      loaded = []
    } else { selected.insert(id) }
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
    let periods = Set([range, detailRange].compactMap { $0 })
    guard connected && EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
      if connected {
        for key in ["appleEnabled", "appleWrite", "externalDelete", "externalMove"] {
          defaults.set(false, forKey: key)
        }
        message = "Calendar access was revoked. Reconnect in System Settings."
      }
      connected = false
      loading = false
      sources = []
      loaded = []
      worker.async { self.snapshots = [:] }
      return
    }
    loading = true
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
          guard let key = Self.identity(raw), lookup[key] == nil else { continue }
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
          rows.append(Occurrence(item: e, start: e.start!, end: e.end!, externalID: key,
            externalModified: raw.lastModifiedDate, externalWritable: raw.calendar.allowsContentModifications,
            externalSource: "\(raw.calendar.source?.title ?? "") · \(raw.calendar.title)"))
          lookup[key] = AppleSnapshot(event: raw, initialModified: raw.lastModifiedDate,
            start: start, end: end, calendarID: raw.calendar.calendarIdentifier,
            displayedStart: e.start!, displayedEnd: e.end!)
        }
      }
      self.snapshots = lookup
      DispatchQueue.main.async {
        guard self.generation == token else { return }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
          self.refresh()
          return
        }
        self.sources = sources
        self.loaded = rows
        self.loading = false
      }
    }
  }
  // Window checks only: show synthetic rows without EventKit access.
  func showForChecks(_ rows: [Occurrence]) { loaded = rows }
  func rename(
    _ o: Occurrence, title: String, notes: String, completion: @escaping (String?) -> Void
  ) {
    guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 500,
      notes.count <= 100000
    else {
      completion("Enable Apple event editing and check the title and notes.")
      return
    }
    mutate(o, edit: .rename(title, notes), completion: completion)
  }
  func deleteOccurrence(_ o: Occurrence, completion: @escaping (String?) -> Void) {
    mutate(o, edit: .delete, completion: completion)
  }
  func move(_ shift: CalendarShift, completion: @escaping (String?) -> Void) {
    mutate(shift.event, edit: .move(shift), completion: completion)
  }
  private enum Change {
    case rename(String, String)
    case move(CalendarShift)
    case delete
  }
  private func mutate(_ o: Occurrence, edit: Change, completion: @escaping (String?) -> Void) {
    let permission: String
    switch edit {
    case .rename: permission = "appleWrite"
    case .move: permission = "externalMove"
    case .delete: permission = "externalDelete"
    }
    guard connected, defaults.bool(forKey: permission), o.externalWritable,
      let key = o.externalID, events.contains(where: {
        $0.externalID == key && $0.start == o.start && $0.end == o.end && $0.externalWritable
      }) else {
      completion("원본을 변경할 수 없습니다. 캘린더 선택과 편집 권한을 확인하세요.")
      return
    }
    worker.async {
      do {
        guard self.defaults.bool(forKey: "appleEnabled"), self.defaults.bool(forKey: permission),
          EKEventStore.authorizationStatus(for: .event) == .fullAccess,
          let snapshot = self.snapshots[key], snapshot.initialModified == o.externalModified,
          snapshot.displayedStart == o.start, snapshot.displayedEnd == o.end,
          self.defaults.stringArray(forKey: "appleCalendarIDs")?.contains(snapshot.calendarID) == true,
          snapshot.event.refresh(), Self.identity(snapshot.event) == key,
          snapshot.event.calendar.allowsContentModifications,
          snapshot.event.lastModifiedDate == snapshot.initialModified,
          snapshot.event.startDate == snapshot.start, snapshot.event.endDate == snapshot.end,
          snapshot.event.isAllDay == o.item.allDay,
          (snapshot.event.title ?? "Untitled event") == o.item.title,
          (snapshot.event.notes ?? "") == o.item.notes
        else {
          throw PlannerError("The calendar is read-only or this event changed. Reopen its details.")
        }
        let e = snapshot.event
        do {
          switch edit {
          case .move(let shift):
            let dates = shift.externalDates(in: Dates.calendar(e.timeZone ?? .current))
            guard dates.1 > dates.0 else { throw PlannerError("일정 시간을 확인하세요.") }
            e.startDate = dates.0
            e.endDate = dates.1
            try self.kit.save(e, span: .thisEvent, commit: true)
          case .rename(let title, let notes):
            e.title = title
            e.notes = notes
            try self.kit.save(e, span: .thisEvent, commit: true)
          case .delete:
            try self.kit.remove(e, span: .thisEvent, commit: true)
          }
        } catch {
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
  @AppStorage("externalMove") var allowMove = false
  @EnvironmentObject var store: Store
  @EnvironmentObject var apple: AppleCalendar
  @AppStorage("externalDelete") var allowDelete = false
  @AppStorage("appleWrite") var write = false
  var body: some View {
    Section("Apple Calendar") {
      if apple.connected {
        ForEach(apple.sources) { s in
          Toggle(
            s.title,
            isOn: Binding(get: { apple.selected.contains(s.id) }, set: { _ in apple.toggle(s.id) }))
        }
        Toggle("외부 일정 제목 및 메모 편집 허용", isOn: $write)
        Toggle("외부 일정 원본 이동 허용", isOn: $allowMove)
        Toggle("외부 일정 원본 삭제 허용", isOn: $allowDelete)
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
    if !apple.hidden.isEmpty || !apple.hiddenLocal.isEmpty {
      Section("숨긴 일정") {
        ForEach(apple.hiddenRows(matching: LibraryQuery(""))) { row in
          HiddenCalendarRow(row: row)
        }
        ForEach(store.data.entries.filter { apple.hiddenLocal.contains($0.id) }) { entry in
          HStack {
            Text(entry.title).lineLimit(1)
            Spacer()
            Button("다시 표시") { apple.setLocalHidden(entry.id, false) }
          }
        }
      }
    }
  }
}
struct HiddenCalendarRow: View {
  @EnvironmentObject private var apple: AppleCalendar
  let row: AppleCalendar.HiddenRow

  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(row.title).lineLimit(1)
        HStack {
          Text(row.date.formatted(date: .abbreviated, time: row.event?.item.allDay == true ? .omitted : .shortened))
          Text(row.event?.externalSource ?? "현재 불러온 일정에 없음").lineLimit(1)
        }.font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      Button("다시 표시") { apple.restore(row.id) }.buttonStyle(.borderless)
    }
  }
}

struct AppleDetails: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject var apple: AppleCalendar
  let dismiss: () -> Void
  let o: Occurrence
  @LocalState var title: String
  @LocalState var notes: String
  @LocalState private var error = ""
  @LocalState private var deleting = false
  @LocalState private var busy = false
  private var editable: Bool { write && o.externalWritable && apple.connected }
  private var dirty: Bool { title != o.item.title || notes != o.item.notes }
  private func complete(_ problem: String?) {
    busy = false
    if let problem { error = problem } else { dismiss() }
  }
  @AppStorage("externalDelete") var allowDelete = false
  @AppStorage("appleWrite") var write = false
  init(o: Occurrence, dismiss: @escaping () -> Void) {
    self.dismiss = dismiss
    self.o = o
    _title = LocalState(initialValue: o.item.title)
    _notes = LocalState(initialValue: o.item.notes)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(o.externalSource.isEmpty ? "외부 일정" : o.externalSource, systemImage: "calendar").foregroundStyle(accent)
      if editable {
        TextField("Title", text: $title)
        TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...8)
      } else {
        sectionTitle(title).lineLimit(2)
        ScrollView { Text(notes).textSelection(.enabled) }.frame(maxHeight: 110)
      }
      Text(
        o.start.formatted(date: .abbreviated, time: o.item.allDay ? .omitted : .shortened) + " – "
          + o.end.formatted(date: .abbreviated, time: o.item.allDay ? .omitted : .shortened)
      ).foregroundStyle(.secondary)
      Text(!o.externalWritable ? "읽기 전용 일정입니다. 이 Mac에서만 숨길 수 있습니다."
        : (!allowDelete ? "원본 삭제는 설정 → Integrations에서 ‘외부 일정 원본 삭제 허용’을 켜세요."
          : "숨기기는 이 Mac에만 적용됩니다. 삭제하면 연결된 캘린더에서도 사라집니다."))
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if dirty { Text("숨기거나 삭제하려면 먼저 변경을 저장하거나 취소하세요.").font(.caption) }
      if !error.isEmpty { Text(error).foregroundStyle(.red).lineLimit(2).help(error) }
      HStack {
        Button("숨기기") { apple.hide(o); dismiss() }.disabled(dirty)
        Button("원본 삭제…", role: .destructive) { deleting = true }.disabled(!allowDelete || !o.externalWritable || !apple.connected || dirty)
        Spacer()
        Button("닫기") { dismiss() }
        if editable {
          Button("저장") {
            busy = true
            apple.rename(o, title: title, notes: notes, completion: complete)
          }
        }
      }
    }.padding(22).frame(width: 470, height: 410, alignment: .topLeading).disabled(busy)
      .confirmationDialog("연결된 캘린더에서 원본을 삭제할까요?", isPresented: $deleting, titleVisibility: .visible) {
        Button("이 일정만 삭제", role: .destructive) {
          busy = true
          apple.deleteOccurrence(o, completion: complete)
        }
        Button("취소", role: .cancel) {}
      } message: {
        Text("\(o.externalSource)\n“\(o.item.title)” · \(o.start.formatted())\n동기화된 기기에도 반영됩니다. 반복 일정은 선택한 회차만 삭제합니다.")
      }
  }
}

struct ExternalMoveEditor: View {
  @EnvironmentObject private var apple: AppleCalendar
  @AppStorage("externalMove") private var allowed = false
  @LocalState private var busy = false
  @LocalState private var problem = ""
  let move: CalendarShift
  let close: () -> Void
  let open: (Sheet) -> Void

  private func range(_ start: Date, _ end: Date) -> String {
    let style: Date.FormatStyle.TimeStyle = move.event.item.allDay ? .omitted : .shortened
    return start.formatted(date: .abbreviated, time: style) + " – " + end.formatted(date: .abbreviated, time: style)
  }

  var body: some View {
    let event = move.event
    let editable = allowed && apple.connected && event.externalWritable
    VStack(alignment: .leading, spacing: 14) {
      Label(event.externalSource, systemImage: "calendar").foregroundStyle(.secondary)
      Text(event.item.title).font(.title2.bold()).lineLimit(2)
      LabeledContent("기존", value: range(event.start, event.end))
      LabeledContent("이동 후", value: range(move.start, move.end))
      Text(editable ? "원본을 이동하면 연결된 기기에도 반영됩니다. 반복 일정은 이번 회차만 이동합니다. Planner에서 실행 취소할 수 없습니다."
        : (event.externalWritable ? "설정 → Integrations에서 외부 일정 원본 이동을 허용할 수 있습니다." : "이 캘린더는 읽기 전용입니다."))
      Text("사본을 선택하면 원본은 유지되고 제목과 시간만 내 일정 초안에 복사됩니다.").font(.caption)
      if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
      HStack {
        Button("취소", action: close).keyboardShortcut(.cancelAction)
        Spacer()
        Button("사본 만들기…") { open(.newEvent(move.localItem())) }
        if editable {
          Button("원본 이동") {
            busy = true
            apple.move(move) { error in
              busy = false
              if let error { problem = error } else { close() }
            }
          }.plannerPrimary()
        }
      }
    }.padding(22).frame(width: 480).fixedSize(horizontal: false, vertical: true).disabled(busy)
  }
}
