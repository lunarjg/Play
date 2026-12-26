import Combine
import Foundation

enum Files {
  static let limit = 12 * 1024 * 1024
  static func read(_ url: URL) throws -> Data {
    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values.isRegularFile == true, let size = values.fileSize, size <= limit else {
      throw PlannerError("Choose a regular file up to 12 MB.")
    }
    let f = try FileHandle(forReadingFrom: url)
    defer { try? f.close() }
    let bytes = try f.read(upToCount: limit + 1) ?? Data()
    guard bytes.count <= limit else { throw PlannerError("File exceeds 12 MB.") }
    return bytes
  }
  static func decode(_ data: Data) throws -> Archive {
    struct Header: Decodable { let version: Int }
    let d = JSONDecoder()
    let version = try d.decode(Header.self, from: data).version
    guard (1...3).contains(version) else {
      throw PlannerError("Unsupported backup version \(version).")
    }
    var a = try d.decode(Archive.self, from: data)
    if version == 1 {
      a.palette = a.palette ?? [:]
      a.version = 2
    }
    if version < 3 {
      a.goals = a.goals ?? []
      a.version = 3
    }
    try validate(a)
    return a
  }
  static func validate(_ a: Archive) throws {
    func require(_ yes: Bool, _ detail: String) throws { if !yes { throw PlannerError(detail) } }
    func dateOK(_ d: Date?) -> Bool {
      d.map { (-4_000_000_000...7_000_000_000).contains($0.timeIntervalSinceReferenceDate) } ?? true
    }
    func amount(_ v: Double) -> Bool { v.isFinite && (0...1_000_000).contains(v) }
    func name(_ s: String) -> Bool {
      !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && s.count <= 500
    }
    func hex(_ s: String) -> Bool {
      s.utf8.count == 6
        && s.utf8.allSatisfy {
          (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }
    }
    try require(
      a.entries.count <= 15000 && a.projects.count <= 1500 && a.logs.count <= 80000,
      "This archive exceeds the item limit.")
    let entries = Set(a.entries.map(\.id))
    let projects = Set(a.projects.map(\.id))
    try require(
      entries.count == a.entries.count && projects.count == a.projects.count
        && Set(a.logs.map(\.id)).count == a.logs.count, "Duplicate identifiers in archive.")
    func links(_ p: UUID?, _ e: UUID?) -> Bool {
      (p.map(projects.contains) ?? true) && (e.map(entries.contains) ?? true)
    }
    for (k, v) in a.palette ?? [:] {
      try require(Category(rawValue: k) != nil && hex(v), "Invalid category color.")
    }
    if let phone = a.phone {
      let recent = phone.recent ?? []
      try require(recent.count <= 1000 && Set(recent.map(\.id)).count == recent.count
        && recent.allSatisfy { phone.receipts[$0.id.uuidString] == "" }, "Invalid mobile recovery history.")
      try require((0...1_000_000_000_000).contains(phone.revision ?? 0) && phone.receipts.count <= 40000 && phone.receipts.allSatisfy { UUID(uuidString: $0.key) != nil && $0.value.count <= 500 }, "Invalid mobile receipts.")
    }
    let trash = a.trash ?? []
    let removed = Set(trash.map(\.id))
    try require(removed.isDisjoint(with: entries) && removed.count == trash.count &&
      trash.allSatisfy { dateOK($0.deleted) && $0.goalIDs.count <= 1500 && $0.logIDs.count <= 80000 },
      "휴지통 데이터가 올바르지 않습니다.")
    var expansionBudget = 0
    for e in a.entries + trash.map(\.item) {
      try require(
        name(e.title) && e.notes.count <= 100000 && amount(e.estimate),
        "Enter an event title (up to 500 characters) and a valid estimate.")
      try require(
        links(e.projectID, nil) && (e.color.map(hex) ?? true)
          && TimeZone(identifier: e.zone) != nil, "Invalid project, color or time zone.")
      try require(
        dateOK(e.start) && dateOK(e.end) && dateOK(e.repeatUntil),
        "Date is outside the supported range.")
      if let days = e.excludedDays {
        let calendar = Dates.calendar(TimeZone(identifier: e.zone)!)
        try require(e.frequency != .none && days.count <= 10000 &&
          days.allSatisfy { dateOK($0) && calendar.startOfDay(for: $0) == $0 },
          "반복 제외 날짜를 확인하세요.")
      }
      if e.status == .unscheduled
        || ([Status.completed, .cancelled].contains(e.status) && e.start == nil)
      {
        try require(
          e.start == nil && e.end == nil && e.frequency == .none && e.repeatUntil == nil,
          "Unscheduled plans cannot carry calendar dates.")
      } else {
        guard let s = e.start, let t = e.end else {
          throw PlannerError("Set both dates or choose Unscheduled.")
        }
        try require(
          (e.allDay ? t >= s : t > s) && t.timeIntervalSince(s) <= 3660 * 86400,
          "Check the event end date (maximum span is ten years).")
        let spacing: Double
        switch e.frequency {
        case .daily: spacing = 1
        case .weekly: spacing = 7
        case .monthly: spacing = 28
        case .yearly: spacing = 365
        case .none: spacing = .infinity
        }
        if !removed.contains(e.id) {
          expansionBudget += 1 + Int((42 + t.timeIntervalSince(s) / 86400) / spacing)
        }
        try require(
          expansionBudget <= 30000,
          "Too many overlapping recurrences for a monthly calendar. Shorten long series or split the archive."
        )
        try require(
          e.repeatUntil.map {
            Dates.calendar(TimeZone(identifier: e.zone)!).compare($0, to: s, toGranularity: .day)
              != .orderedAscending
          } ?? true, "Repeat end precedes the start.")
      }
      try require(e.reminder.map { (0...40320).contains($0) } ?? true, "Invalid reminder interval.")
    }
    let goals = a.goals ?? []
    try require(
      goals.count <= 1500 && Set(goals.map(\.id)).count == goals.count,
      "Invalid or duplicate goals.")
    for g in goals {
      try require(
        name(g.title) && dateOK(g.start) && dateOK(g.due) && links(g.projectID, nil)
          && g.steps.isSubset(of: entries) && g.steps.count <= 500,
        "Check the goal title and linked items.")
      try require(
        g.hours.isFinite && (0.01...100000).contains(g.hours)
          && (g.due.map { Dates.local.startOfDay(for: $0) >= Dates.local.startOfDay(for: g.start) }
            ?? true),
        "Check the target hours and end date.")
    }
    for p in a.projects {
      try require(
        name(p.title) && (1...1000).contains(p.chapters) && (0...p.chapters).contains(p.baseline)
          && (1...p.chapters).contains(p.target) && p.target >= p.baseline
          && p.done.allSatisfy { (1...p.chapters).contains($0) },
        "Check the project title, chapters and target.")
      if let b = p.book {
        try require(
          !b.id.isEmpty && b.id.count <= 200 && name(b.title) && b.author.count <= 500
            && (b.edition ?? "").count <= 500 && b.chapters.count == p.chapters
            && (b.catalogVersion.map { (0...1_000_000).contains($0) } ?? true)
            && (b.categories.map { $0.count <= 50 && $0.allSatisfy { !$0.isEmpty && $0.count <= 100 } } ?? true)
            && b.chapters.allSatisfy {
              $0.label.count <= 50 && $0.title.count <= 1000
            }, "Check the linked textbook and its chapters.")
      }
      try require(
        (0...1440).contains(p.dailyMinutes ?? 0) && dateOK(p.due) && dateOK(p.weeklyFrom) && amount(p.estimate) && (0...168).contains(p.weekly)
          && [p.goal, p.notes, p.progress, p.weeklyGoal, p.questions, p.ideas, p.stage, p.paper]
            .allSatisfy { $0.count <= 100000 },
        "Check project hours and notes.")
    }
    func validBook(_ book: StudyBook?) -> Bool {
      guard let book else { return true }
      return !book.id.isEmpty && book.id.count <= 200 && name(book.title)
    }
    for l in a.logs {
      try require(
        dateOK(l.date) && l.seconds.isFinite && (0...86400 * 366).contains(l.seconds)
          && validBook(l.studyBook) && links(l.projectID, l.entryID), "Invalid time record.")
    }
    if let t = a.clock {
      try require(t.focusMinutes.map { [25, 50].contains($0) } ?? true,
        "지원하지 않는 집중 시간입니다.")
      try require(dateOK(t.restUntil) && (t.restUntil == nil || (t.started == nil && t.focusMinutes != nil)),
        "휴식 시간을 확인하세요.")
      try require(
        (t.elapsed.map { $0.isFinite && (0...1e12).contains($0) } ?? true) && dateOK(t.started)
          && validBook(t.studyBook) && links(t.projectID, t.entryID), "Invalid running timer.")
    }
  }
  static func encode(_ a: Archive) throws -> Data {
    try validate(a)
    let e = JSONEncoder()
    e.outputFormatting = [.sortedKeys]
    let b = try e.encode(a)
    guard b.count <= limit else { throw PlannerError("Archive is larger than 12 MB.") }
    return b
  }
}

final class Store: ObservableObject {
  private enum EventChange {
    case saved(Entry, Entry?)
    case detached(Entry, Entry, Entry)
    case deleted(DeletedEntry)
    case batch([Entry], [Entry], [DeletedEntry])
    func touches(_ id: UUID) -> Bool {
      switch self {
      case .batch(let before, let after, _): return (before + after).contains { $0.id == id }
      case .detached(_, _, let single) where single.id == id: return true
      default: return item.id == id
      }
    }
    var item: Entry {
      switch self {
      case .saved(let item, _), .detached(let item, _, _): return item
      case .deleted(let record): return record.item
      case .batch(let before, let after, _): return before.first ?? after[0]
      }
    }
  }
  @Published private var undoStack: [EventChange] = []
  var undoTitle: String? { undoStack.last?.item.title }
  private func record(_ action: EventChange) {
    undoStack = Array(undoStack.suffix(19)) + [action]
  }
  @Published private(set) var data = Archive()
  @Published var message: String?
  private(set) var blocked = false
  let folder: URL
  var primary: URL { folder.appendingPathComponent("planner.json") }
  var backup: URL { folder.appendingPathComponent("previous.json") }
  init(folder: URL) {
    self.folder = folder
    do {
      try FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      if FileManager.default.fileExists(atPath: primary.path) {
        data = try Files.decode(Files.read(primary))
      } else if FileManager.default.fileExists(atPath: backup.path) {
        throw PlannerError("Primary file is missing.")
      }
    } catch {
      blocked = true
      message =
        "Storage needs recovery. Your files are preserved. Use Settings → Restore previous save or Import JSON. \(error.localizedDescription)"
    }
  }
  @discardableResult func change(_ edit: (inout Archive) throws -> Void) -> Bool {
    do {
      guard !blocked else { throw PlannerError("Restore a valid backup in Settings first.") }
      var proposed = data
      try edit(&proposed)
      try commit(proposed)
      return true
    } catch {
      message = error.localizedDescription
      return false
    }
  }
  private func commit(_ proposed: Archive) throws {
    var a = proposed
    if let phone = a.phone {
      let previous = data.phone?.pair == phone.pair ? data.phone?.revision ?? 0 : 0
      let revision = max(previous, phone.revision ?? 0)
      guard revision < 1_000_000_000_000 else { throw PlannerError("Invalid mobile revision.") }
      a.phone?.revision = revision + 1
    }
    let bytes = try Files.encode(a)
    if FileManager.default.fileExists(atPath: primary.path) {
      if blocked {
        try FileManager.default.copyItem(
          at: primary, to: folder.appendingPathComponent("recovered-\(UUID()).json"))
      } else {
        let old = try Files.read(primary)
        _ = try Files.decode(old)
        try old.write(to: backup, options: .atomic)
      }
    }
    try bytes.write(to: primary, options: .atomic)
    blocked = false
    data = a
  }
  func restore(_ url: URL) throws {
    var recovered = try Files.decode(Files.read(url))
    try PhoneLink.reconcile(data, into: &recovered)
    try commit(recovered)
    undoStack.removeAll()
  }
  func export(_ url: URL) throws {
    guard !blocked else { throw PlannerError("Recover the store first.") }
    try Files.encode(data).write(to: url, options: .atomic)
  }
  func saveProject(_ draft: Project, replacing original: Project?) -> Bool {
    change { archive in
      let index = archive.projects.firstIndex { $0.id == draft.id }
      if let original, let index, original.id == draft.id {
        let current = archive.projects[index]
        var merged = draft
        if current != original {
          // Combine independent chapter toggles only if the book and range still match.
          var baseline = original
          baseline.done = current.done
          guard baseline == current, draft.book == original.book, draft.chapters == original.chapters,
                draft.tracksChapters == original.tracksChapters, draft.kind == original.kind,
                draft.baseline == original.baseline, draft.target == original.target else {
            throw PlannerError("프로젝트가 변경되었습니다. 초안을 복사한 후 다시 열어 주세요.")
          }
          merged.done = current.done.union(draft.done.subtracting(original.done))
            .subtracting(original.done.subtracting(draft.done))
        }
        archive.projects[index] = merged
      } else if original == nil && index == nil {
        archive.projects.append(draft)
      } else {
        throw PlannerError("프로젝트가 삭제되었거나 이미 존재합니다. 다시 열어 주세요.")
      }
    }
  }
  func save(_ item: Entry, replacing original: Entry? = nil) -> Bool {
    let ok = change { a in
      guard a.entries.first(where: { $0.id == item.id }) == original else {
        throw PlannerError("This entry changed or was deleted. Copy your edits and reopen it.")
      }
      if let i = a.entries.firstIndex(where: { $0.id == item.id }) {
        a.entries[i] = item
      } else {
        a.entries.append(item)
      }
    }
    if ok && item != original { record(.saved(item, original)) }
    return ok
  }

  func changeOccurrence(_ o: Occurrence, to replacement: Entry?) -> Bool {
    guard o.externalID == nil, let start = o.seriesStart, o.item.frequency != .none,
      let zone = TimeZone(identifier: o.item.zone) else {
      message = "반복 일정을 다시 열어 주세요."
      return false
    }
    var series = o.item
    let day = Dates.calendar(zone).startOfDay(for: start)
    if series.excludedDays == nil { series.excludedDays = [] }
    series.excludedDays?.insert(day)
    guard let replacement else { return save(series, replacing: o.item) }
    let ok = change { a in
      guard let i = a.entries.firstIndex(of: o.item), replacement.frequency == .none,
        !a.entries.contains(where: { $0.id == replacement.id }) else {
        throw PlannerError("일정이 변경되었습니다. 다시 열어 주세요.")
      }
      a.entries[i] = series
      a.entries.append(replacement)
    }
    if ok { record(.detached(series, o.item, replacement)) }
    return ok
  }

  static func moveToTrash(_ item: Entry, in a: inout Archive, mobileID: UUID? = nil) throws -> DeletedEntry {
    guard let index = a.entries.firstIndex(of: item) else {
      throw PlannerError("일정이 변경되었거나 이미 삭제되었습니다. 다시 열어 주세요.")
    }
    let id = item.id
    guard a.clock?.entryID != id else {
      throw PlannerError("연결된 집중 타이머를 종료한 뒤 휴지통으로 옮겨 주세요.")
    }
    let removed = DeletedEntry(item: item, deleted: Date(),
      goalIDs: Set((a.goals ?? []).filter { $0.steps.contains(id) }.map(\.id)),
      logIDs: Set(a.logs.filter { $0.entryID == id }.map(\.id)), mobileDeletionID: mobileID)
    a.entries.remove(at: index)
    for i in (a.goals ?? []).indices { a.goals?[i].steps.remove(id) }
    for i in a.logs.indices where a.logs[i].entryID == id { a.logs[i].entryID = nil }
    if a.trash == nil { a.trash = [] }
    a.trash?.append(removed)
    return removed
  }

  static func recover(_ row: DeletedEntry, in a: inout Archive) throws {
    guard let index = a.trash?.firstIndex(of: row), !a.entries.contains(where: { $0.id == row.id })
    else { throw PlannerError("휴지통이 변경되었습니다. 목록을 다시 확인하세요.") }
    a.trash?.remove(at: index)
    a.entries.append(row.item)
    for i in (a.goals ?? []).indices {
      guard let goal = a.goals?[i], goal.metric == .checklist,
            goal.steps.count < 500, row.goalIDs.contains(goal.id) else { continue }
      a.goals?[i].steps.insert(row.id)
    }
    for i in a.logs.indices where row.logIDs.contains(a.logs[i].id) && a.logs[i].entryID == nil {
      a.logs[i].entryID = row.id
    }
  }

  @discardableResult func delete(_ original: Entry) -> Bool {
    var row: DeletedEntry?
    let ok = change { row = try Self.moveToTrash(original, in: &$0) }
    if ok, let row { record(.deleted(row)) }
    return ok
  }

  @discardableResult func recover(_ row: DeletedEntry) -> Bool {
    let ok = change { try Self.recover(row, in: &$0) }
    if ok {
      undoStack.removeAll { $0.touches(row.id) }
      record(.saved(row.item, nil))
    }
    return ok
  }

  @discardableResult func purge(_ row: DeletedEntry) -> Bool {
    let ok = change { a in
      guard let i = a.trash?.firstIndex(of: row) else { throw PlannerError("이미 삭제된 항목입니다.") }
      a.trash?.remove(at: i)
      // Do not re-create a purged item from an old phone operation on backup restore.
      a.phone?.recent?.removeAll { $0.id == row.id || $0.item == row.id }
    }
    if ok { undoStack.removeAll { $0.touches(row.id) } }
    return ok
  }

  // Only one-off local events participate. Each gesture is a single archive write.
  @discardableResult func batch(_ before: [Entry], to after: [Entry]) -> Bool {
    guard !before.isEmpty || !after.isEmpty,
      (before + after).allSatisfy({ $0.frequency == .none }),
      before.isEmpty || after.isEmpty || before.map(\.id) == after.map(\.id),
      Set(before.map(\.id)).count == before.count else { return false }
    var rows = [DeletedEntry]()
    let ok = change { archive in
      if before.isEmpty { archive.entries.append(contentsOf: after) }
      else if after.isEmpty {
        for item in before { rows.append(try Self.moveToTrash(item, in: &archive)) }
      } else {
        try Self.replaceGroup(before, with: after, in: &archive)
      }
    }
    if ok { record(.batch(before, after, rows)) }
    return ok
  }

  private static func replaceGroup(_ before: [Entry], with after: [Entry], in archive: inout Archive) throws {
    for (item, updated) in zip(before, after) {
      guard let i = archive.entries.firstIndex(of: item) else {
        throw PlannerError("선택한 일정이 변경되었습니다. 다시 선택해 주세요.")
      }
      archive.entries[i] = updated
    }
  }

  @discardableResult func undoEvent() -> Bool {
    guard let action = undoStack.last else { return false }
    if case .batch(_, let after, let rows) = action,
      !after.allSatisfy({ data.entries.contains($0) }) || !rows.allSatisfy({ data.trash?.contains($0) == true }) {
      undoStack.removeLast()
      message = "변경된 일정이 포함되어 묶음 실행 취소를 건너뛰었습니다."
      return false
    }
    if case .detached(let series, _, let single) = action,
      !data.entries.contains(series) || !data.entries.contains(single)
        || data.logs.contains(where: { $0.entryID == single.id })
        || data.goals?.contains(where: { $0.steps.contains(single.id) }) == true {
      undoStack.removeLast()
      message = "변경되거나 연결된 회차는 실행 취소에서 제외했습니다."
      return false
    }
    if case .saved(let current, _) = action, !data.entries.contains(current) {
      undoStack.removeAll { $0.touches(current.id) }
      message = "다른 곳에서 변경된 일정은 실행 취소에서 제외했습니다."
      return false
    }
    let ok = change { a in
      switch action {
      case .saved(let current, let before):
        guard let index = a.entries.firstIndex(of: current) else {
          throw PlannerError("이후 일정이 변경되어 실행 취소할 수 없습니다.")
        }
        if let before { a.entries[index] = before }
        else { _ = try Self.moveToTrash(current, in: &a) }
      case .detached(let series, let before, let single):
        guard let i = a.entries.firstIndex(of: series), a.clock?.entryID != single.id else {
          throw PlannerError("회차와 연결된 집중 타이머를 확인하세요.")
        }
        a.entries[i] = before
        a.entries.removeAll { $0 == single }
      case .deleted(let row): try Self.recover(row, in: &a)
      case .batch(let before, let after, let rows):
        if before.isEmpty {
          for item in after { _ = try Self.moveToTrash(item, in: &a) }
        } else if after.isEmpty {
          for row in rows { try Self.recover(row, in: &a) }
        } else {
          try Self.replaceGroup(after, with: before, in: &a)
        }
      }
    }
    if ok { undoStack.removeLast() }
    return ok
  }
  static func flushClock(_ a: inout Archive, now: Date, in c: Calendar = Dates.local) {
    guard let clock = a.clock, var cursor = clock.started else { return }
    let now = clock.cutoff(now)
    a.clock?.elapsed = (clock.elapsed ?? 0) + max(0, now.timeIntervalSince(cursor))
    while cursor < now {
      let next = min(now, Dates.add(1, to: c.startOfDay(for: cursor), in: c))
      a.logs.append(
        WorkLog(
          date: cursor, seconds: next.timeIntervalSince(cursor), projectID: clock.projectID,
          entryID: clock.entryID, studyBook: clock.studyBook))
      cursor = next
    }
    a.clock?.started = nil
  }
  func start(project: UUID?, entry: UUID?, focusMinutes: Int? = nil) {
    change { a in
      guard a.clock == nil else { throw PlannerError("Stop the current session first.") }
      let book = a.projects.first { $0.id == project && $0.kind == .study }?.book
      a.clock = ClockState(focusMinutes: focusMinutes, projectID: project, entryID: entry, started: Date(),
        studyBook: book.map(StudyBook.init))
    }
  }
  @discardableResult func beginBreakIfDue(at now: Date) -> Bool {
    guard let deadline = data.clock?.deadline, let minutes = data.clock?.focusMinutes,
      now >= deadline else { return false }
    return change { a in
      Self.flushClock(&a, now: deadline)
      a.clock?.restUntil = deadline.addingTimeInterval(Double(minutes * 12))
    }
  }

  func pauseResume(at now: Date = Date()) {
    guard let clock = data.clock else { return }
    if let deadline = clock.deadline, now >= deadline {
      beginBreakIfDue(at: now)
      return
    }
    change { a in
      if clock.restUntil != nil {
        a.clock?.elapsed = 0
        a.clock?.restUntil = nil
        a.clock?.started = now
      } else if clock.started == nil {
        a.clock?.started = now
      } else {
        Self.flushClock(&a, now: now)
      }
    }
  }
  func stop() {
    change { a in
      Self.flushClock(&a, now: Date())
      a.clock = nil
    }
  }
}
