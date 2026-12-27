import Foundation

struct PhoneHistory: Codable, Equatable {
  var pair = UUID()
  var revision: Int? = 0
  // An empty message means the edit was accepted. Receipts and data commit together.
  var receipts: [String: String] = [:]
  // Saved locally only. A restored archive may predate acknowledged phone edits.
  var recent: [PhoneOperation]?
}

struct PhoneOperation: Codable, Equatable {
  let id: UUID
  let action: String
  var item: UUID?
  var before: Status?
  var payload: String?
  var title: String?
  var category: Category?
  var day: String?
  var zone: String?
  var project: UUID?
  var seconds: Double?
  var time: Double?
  var hours: Double?
  var chapter: Int?
  var marked: Bool?
  // "link": catalog book id, its chapter count as seen on the phone, goal range and whether
  // the chapters before the range are already finished.
  // For chapter/focus, nil is a legacy client and "" means explicitly unlinked.
  var book: String?
  var stages: Int?
  var from: Int?
  var through: Int?
  var finished: Bool?
}

struct PhoneQueue: Codable {
  var kind = "phone-edits"
  var format = 1
  let pair: UUID
  var operations: [PhoneOperation]
}

enum PhoneLink {
  static let snapshotName = "WinterPlanner-Mac.json"
  static let queueName = "WinterPlanner-Android.json"

  static func civil(_ date: Date, _ c: Calendar) -> String {
    let p = c.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
  }

  static func merge(_ q: PhoneQueue, into a: inout Archive, catalog: Catalog? = Catalog.bundled) throws {
    guard var history = a.phone, q.kind == "phone-edits", q.format == 1,
      q.pair == history.pair, q.operations.count <= 1000
    else { throw PlannerError("Choose an Android changes file paired with this planner (up to 1,000 edits).") }
    for op in q.operations where history.receipts[op.id.uuidString] == nil {
      guard history.receipts.count < 40000 else { throw PlannerError("Mobile receipt limit reached. Export a backup.") }
      do {
        try apply(op, to: &a, catalog: catalog)
        history.receipts[op.id.uuidString] = ""
        if history.recent == nil { history.recent = [] }
        history.recent?.append(op)
      } catch {
        history.receipts[op.id.uuidString] = String(error.localizedDescription.prefix(500))
      }
    }
    if let recent = history.recent {
      // Bound replay bodies independently of receipts. Reconcile fails closed
      // when a backup needs a body that is no longer available.
      var budget = 2 * 1024 * 1024
      var keep: [PhoneOperation] = []
      let encoder = JSONEncoder()
      for edit in recent.suffix(1000).reversed() {
        if edit.action == "sharedNotes" {
          budget -= try encoder.encode(edit).count
          if budget < 0 { continue }
        }
        keep.append(edit)
      }
      history.recent = Array(keep.reversed())
    }
    a.phone = history
  }

  // Never acknowledge a successful change unless its effect was part of the backup
  // or could be replayed in its original order. Failed attempts do not touch disk.
  static func reconcile(_ live: Archive, into restored: inout Archive) throws {
    guard let old = live.phone, let saved = restored.phone, saved.pair == old.pair else { return }
    var missing = Set<String>()
    for (id, reason) in old.receipts {
      if let prior = saved.receipts[id] {
        guard prior == reason else { throw PlannerError("모바일 처리 이력이 충돌합니다. 다른 백업을 선택하세요.") }
      } else if reason.isEmpty {
        missing.insert(id)
      } else {
        restored.phone?.receipts[id] = reason
      }
    }
    let edits = (old.recent ?? []).filter { missing.contains($0.id.uuidString) }
    guard edits.count == missing.count else {
      throw PlannerError("이 백업에는 복구할 수 없는 모바일 변경이 있습니다. 최신 백업을 선택하세요. 기존 데이터는 유지됩니다.")
    }
    guard !edits.isEmpty else { return }
    guard !saved.receipts.contains(where: { $0.value.isEmpty && old.receipts[$0.key] == nil }) else {
      throw PlannerError("백업과 현재 기기의 모바일 변경 이력이 갈라져 복원을 중단했습니다.")
    }
    for edit in edits {
      if edit.action == "chapter" {
        guard let current = live.projects.first(where: { $0.id == edit.project }),
              let prior = restored.projects.first(where: { $0.id == edit.project }),
              prior.book == current.book, prior.chapters == current.chapters,
              prior.baseline == current.baseline, prior.target == current.target,
              prior.tracksChapters == current.tracksChapters else {
          throw PlannerError("교재나 학습 범위가 달라 진도를 복구할 수 없습니다. 다른 백업을 선택하세요.")
        }
      }
      try merge(PhoneQueue(pair: old.pair, operations: [edit]), into: &restored)
      if edit.action == "focus", restored.phone?.receipts[edit.id.uuidString] == "",
        let i = restored.logs.firstIndex(where: { $0.id == edit.id }),
        let original = live.logs.first(where: { $0.id == edit.id }) {
        restored.logs[i].studyBook = original.studyBook
      }
    }
    guard missing.allSatisfy({ restored.phone?.receipts[$0] == "" }) else {
      throw PlannerError("모바일 변경과 충돌해 복원을 중단했습니다. 기존 데이터는 유지됩니다.")
    }
  }

  private static func apply(_ op: PhoneOperation, to a: inout Archive, catalog: Catalog?) throws {
    if (op.action == "chapter" || op.action == "focus"), let expected = op.book {
      let linked = a.projects.first { $0.id == op.project && $0.kind == .study }?.book?.id
      guard (linked ?? "") == expected else {
        throw PlannerError("The textbook changed on Mac. Review this edit before recording it again.")
      }
    }
    switch op.action {
    case "sharedNotes":
      struct Edit: Decodable { let token: UUID; let prior, values: [String] }
      let edit = try JSONDecoder().decode(Edit.self, from: Data((op.payload ?? "").utf8))
      guard let i = a.projects.firstIndex(where: { $0.id == op.item }),
        a.projects[i].mobileNotesID == edit.token, noteFields(a.projects[i]) == edit.prior,
        edit.values.count == edit.prior.count, edit.values.allSatisfy({ $0.utf8.count <= 100000 })
      else { throw PlannerError("공유 설정이나 노트가 변경됐습니다. 최신 내용을 확인하세요.") }
      var p = a.projects[i]
      p.goal = edit.values[0]; p.notes = edit.values[1]
      if p.kind != .study {
        p.progress = edit.values[2]; p.weeklyGoal = edit.values[3]; p.questions = edit.values[4]
        p.ideas = edit.values[5]; p.stage = edit.values[6]; p.paper = edit.values[7]
      }
      var copy = a
      copy.projects[i] = p
      try Files.validate(copy)
      a = copy
    case "goalPlan", "removeGoal", "projectPlan":
      var copy = a
      try planningEdit(op, in: &copy)
      try Files.validate(copy)
      a = copy
    case "project", "target":
      guard let title = op.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
        title.count <= 500, let hours = op.hours, hours.isFinite else { throw PlannerError("이름과 시간을 확인하세요.") }
      let conflict = PlannerError("Mac에서 목표나 프로젝트가 변경되었습니다.")
      if op.action == "target" {
        guard (0.01...100000).contains(hours), let i = a.goals?.firstIndex(where: { $0.id == op.item }),
          let old = a.goals?[i], old.metric == .focus, old.title == op.payload, old.hours == op.seconds
        else { throw conflict }
        a.goals?[i].hours = hours
        a.goals?[i].title = title
      } else {
        guard (0...168).contains(hours) else { throw PlannerError("주간 목표는 0~168시간입니다.") }
        if let id = op.item {
          guard let i = a.projects.firstIndex(where: { $0.id == id }), a.projects[i].title == op.payload,
            a.projects[i].weekly == op.seconds else { throw conflict }
          a.projects[i].weekly = hours
          a.projects[i].title = title
        } else {
          guard a.projects.count < 1500, !a.projects.contains(where: { $0.id == op.id }) else { throw conflict }
          var project = Project()
          project.id = op.id
          project.title = title
          project.kind = op.marked == true ? .research : .study
          project.weekly = hours
          project.tracksChapters = false
          a.projects.append(project)
        }
      }
    case "schedule", "edit", "trash", "restore", "detach":
      var copy = a
      try calendarEdit(op, in: &copy)
      try Files.validate(copy)
      a = copy
    case "complete", "reopen":
      guard let i = a.entries.firstIndex(where: { $0.id == op.item }) else {
        throw PlannerError("This item was deleted on Mac.")
      }
      let current = a.entries[i].status
      if op.action == "complete", current == .completed { return }
      guard let before = op.before, before == current else {
        throw PlannerError("Status changed on Mac. Review the latest item before trying again.")
      }
      if op.action == "complete", current != .cancelled {
        a.entries[i].beforeCompletion = current
        a.entries[i].status = .completed
      } else if op.action == "reopen", current == .completed {
        a.entries[i].status = a.entries[i].beforeCompletion ?? (a.entries[i].start == nil ? .unscheduled : .confirmed)
        a.entries[i].beforeCompletion = nil
      } else { throw PlannerError("This status change is unavailable.") }
    case "add":
      let title = (op.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !title.isEmpty, title.count <= 500, a.entries.count < 15000,
        !a.entries.contains(where: { $0.id == op.id }) else { throw PlannerError("Invalid or duplicate planner item.") }
      var e = Entry()
      e.id = op.id
      e.title = title
      e.category = op.category ?? .personal
      e.status = .unscheduled
      if let day = op.day {
        guard let zone = op.zone.flatMap(TimeZone.init(identifier:)), day.count == 10 else {
          throw PlannerError("Invalid date or time zone.")
        }
        let p = day.split(separator: "-").compactMap { Int($0) }
        let c = Dates.calendar(zone)
        guard p.count == 3, (1900...2200).contains(p[0]), (1...12).contains(p[1]), (1...31).contains(p[2]),
          let date = c.date(from: DateComponents(year: p[0], month: p[1], day: p[2])), civil(date, c) == day
        else { throw PlannerError("Invalid calendar day.") }
        e.start = date; e.end = date; e.zone = zone.identifier; e.status = .confirmed
      }
      a.entries.append(e)
    case "goal":
      let title = (op.title ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
      guard !title.isEmpty, title.count <= 500, let hours = op.hours, hours.isFinite,
        (0.01...100000).contains(hours), let time = op.time, time.isFinite,
        (-2_000_000_000...7_000_000_000).contains(time),
        op.project.map({ id in a.projects.contains { $0.id == id } }) ?? true,
        (a.goals ?? []).count < 1500, !(a.goals ?? []).contains(where: { $0.id == op.id })
      else { throw PlannerError("Check the goal title, target hours and project.") }
      var goal = Goal()
      goal.id = op.id; goal.title = title; goal.hours = hours; goal.projectID = op.project
      goal.start = Dates.local.startOfDay(for: Date(timeIntervalSince1970:time))
      if a.goals == nil { a.goals = [] }
      a.goals?.append(goal)
    case "chapter":
      guard let i = a.projects.firstIndex(where: { $0.id == op.project }),
        a.projects[i].kind == .study, a.projects[i].tracksChapters != false,
        let n = op.chapter, n > a.projects[i].baseline, n <= a.projects[i].chapters,
        let marked = op.marked
      else { throw PlannerError("The book or chapter range changed on Mac.") }
      if marked { a.projects[i].done.insert(n) } else { a.projects[i].done.remove(n) }
    case "link":
      guard let catalog, let id = op.book, let book = catalog.book(id) else {
        throw PlannerError("This textbook is not in the Mac catalog. Update Winter Planner on Mac.")
      }
      guard op.stages == book.stages.count, let from = op.from, let through = op.through else {
        throw PlannerError("The textbook catalog differs between devices. Link this book on Mac.")
      }
      var p: Project
      let index = a.projects.firstIndex(where: { $0.id == (op.project ?? op.id) })
      if let index {
        p = a.projects[index]
        guard p.kind == .study, p.book == nil || p.book?.id == id else {
          throw PlannerError("This project is linked to another textbook on Mac.")
        }
      } else {
        guard op.project == nil, a.projects.count < 1500 else {
          throw PlannerError("This project was deleted on Mac.")
        }
        p = Project()
        p.id = op.id
        p.title = String((op.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
      }
      try p.link(book, catalogVersion: catalog.version)
      try p.plan(from: from, through: through, finished: op.finished ?? false)
      if let index { a.projects[index] = p } else { a.projects.append(p) }
    case "focus":
      guard let sec = op.seconds, sec.isFinite, (1...86400).contains(sec),
        let time = op.time, time.isFinite, (-2_000_000_000...7_000_000_000).contains(time),
        op.project.map({ id in a.projects.contains { $0.id == id } }) ?? true,
        op.item.map({ id in a.entries.contains { $0.id == id } }) ?? true,
        a.logs.count < 80000, !a.logs.contains(where: { $0.id == op.id })
      else { throw PlannerError("Check the focus duration and linked project.") }
      let book = a.projects.first { $0.id == op.project && $0.kind == .study }?.book
      a.logs.append(WorkLog(id: op.id, date: Date(timeIntervalSince1970: time), seconds: sec,
        projectID: op.project, entryID: op.item, studyBook: book.map(StudyBook.init)))
    default: throw PlannerError("Unknown mobile edit. Update the planner.")
    }
  }

  private static func noteFields(_ p: Project) -> [String] {
    [p.goal, p.notes] + (p.kind == .study ? [] : [p.progress, p.weeklyGoal, p.questions, p.ideas, p.stage, p.paper])
  }

  static func snapshot(_ a: Archive, now: Date = Date()) throws -> Data {
    guard let history = a.phone else { throw PlannerError("Enable mobile sharing first.") }
    let c = Dates.local
    let today = c.startOfDay(for: now)
    let lo = Dates.add(-45, to: today), hi = Dates.add(181, to: today)
    var agenda: [[String: Any]] = []
    var items: [[String: Any]] = []
    for e in a.entries {
      var row: [String: Any] = ["id": e.id.uuidString, "title": e.title, "category": e.category.rawValue,
        "status": e.status.rawValue, "frequency": e.frequency.rawValue, "color": e.color ?? a.palette?[e.category.rawValue] ?? e.category.hex]
      if let before = e.beforeCompletion { row["restoreStatus"] = before.rawValue }
      if let start = e.start { row["startDay"] = civil(start, e.allDay ? Dates.calendar(TimeZone(identifier: e.zone) ?? .current) : c) }
      row["stamp"] = try stamp(e)
      row["detailStamp"] = try detailStamp(e)
      row["explicitColor"] = e.color != nil
      row["task"] = e.isTask == true
      row["countdown"] = e.countdown == true
      row["priority"] = e.priority.rawValue
      row["estimate"] = e.estimate
      if let project = e.projectID { row["project"] = project.uuidString }
      if let days = e.excludedDays {
        let series = Dates.calendar(TimeZone(identifier: e.zone) ?? c.timeZone)
        row["excluded"] = days.sorted().map { civil($0, series) }
      }
      row["allDay"] = e.start == nil || e.allDay
      row["eventZone"] = e.zone
      if let end = e.end {
        row["lastDay"] = civil(end, e.allDay ? Dates.calendar(TimeZone(identifier: e.zone) ?? .current) : c)
        if !e.allDay { row["finish"] = end.timeIntervalSince1970 }
      }
      if !e.allDay, let start = e.start { row["begin"] = start.timeIntervalSince1970 }
      if let until = e.repeatUntil { row["until"] = civil(until, Dates.calendar(TimeZone(identifier: e.zone) ?? .current)) }
      items.append(row)
      for o in Layout.occurrences(e, from: lo, to: hi, in: c) {
        guard agenda.count < 65000 else { throw PlannerError("Too many occurrences in the mobile date range.") }
        var line: [String: Any] = ["item": e.id.uuidString, "first": civil(o.start, c), "last": civil(o.lastDay(in: c), c)]
        if !e.allDay { line["time"] = o.start.timeIntervalSince1970; line["finish"] = o.end.timeIntervalSince1970 }
        agenda.append(line)
      }
    }
    // Aggregate locally. Do not upload individual study sessions or private notes.
    var days: [String: Double] = [:], totals: [UUID: Double] = [:]
    let firstDay = Dates.add(-29, to: today), tomorrow = Dates.add(1, to: today)
    let historyStart = Dates.add(-119, to: today)
    var byProject: [UUID: [String: Double]] = [:], byCategory: [String: [String: Double]] = [:]
    var lifetime: [UUID: Double] = [:]
    var categories: [UUID: String] = [:]
    for entry in a.entries { categories[entry.id] = entry.category.rawValue }
    for log in a.logs where log.date < tomorrow {
      if let id = log.projectID { lifetime[id, default: 0] += log.seconds }
      guard log.date >= historyStart else { continue }
      let day = civil(log.date, c)
      let category = log.entryID.flatMap { categories[$0] } ?? "Other"
      byCategory[category, default: [:]][day, default: 0] += log.seconds
      if let id = log.projectID { byProject[id, default: [:]][day, default: 0] += log.seconds }
      days[civil(log.date,c), default: 0] += log.seconds
      if log.date >= firstDay, let id = log.projectID { totals[id, default: 0] += log.seconds }
    }
    let progress = StudyProgress(a, now: now, in: c)
    let projects: [[String: Any]] = a.projects.map { book in
      var row: [String: Any] = ["id": book.id.uuidString, "title": book.title, "kind": book.kind.rawValue,
        "weekly": book.weekly, "monthSeconds": totals[book.id] ?? 0]
      row["planStamp"] = planStamp(book)
      row["daily"] = byProject[book.id] ?? [:]
      row["lifetime"] = lifetime[book.id] ?? 0
      if let forecast = progress.forecast(book) { row["forecast"] = civil(forecast, c) }
      if let token = book.mobileNotesID {
        row["notesToken"] = token.uuidString
        row["sharedNotes"] = noteFields(book)
      }
      row["estimate"] = book.estimate
      if let due = book.due { row["due"] = civil(due,c) }
      if book.kind == .study && book.tracksChapters != false {
        row["chapters"] = book.chapters; row["baseline"] = book.baseline
        row["target"] = book.target; row["done"] = book.done.sorted()
      }
      // Focus tracking needs the book identity even without chapter tracking.
      if book.kind == .study, let link = book.book {
        row["book"] = ["id": link.id, "title": link.title, "author": link.author, "edition": link.edition ?? "",
          "categories": link.categories ?? []] as [String: Any]
        if book.tracksChapters != false {
          row["chapterLabels"] = link.chapters.map(\.label)
          row["chapterTitles"] = link.chapters.map(\.title)
        }
      }
      return row
    }
    let goals: [[String: Any]] = (a.goals ?? []).map { goal in
      let (n, target) = goal.progress(a, now: now, in: c)
      var row: [String: Any] = ["id": goal.id.uuidString, "title": goal.title, "current": n, "target": target,
        "metric": goal.metric.rawValue, "start": civil(goal.start,c)]
      row["planStamp"] = planStamp(goal)
      if let due = goal.due { row["due"] = civil(due,c) }
      if let project = goal.projectID { row["project"] = project.uuidString }
      if goal.metric == .checklist { row["steps"] = goal.steps.map { $0.uuidString }.sorted() }
      return row
    }
    let deleted: [[String: Any]] = try (a.trash ?? []).map {
      ["id": $0.id.uuidString, "title": $0.item.title, "stamp": try deletionStamp($0)]
    }
    let json: [String: Any] = ["kind": "mobile-snapshot", "format": 1, "pair": history.pair.uuidString, "receipts": history.receipts,
      "revision": history.revision ?? 0, "from": civil(lo, c), "until": civil(Dates.add(-1, to: hi), c), "zone": c.timeZone.identifier,
      "mobileVersion": 18, "categoryDays": byCategory, "historyStart": civil(historyStart,c), "dailySeconds": days, "asOf": civil(today,c), "trash": deleted, "items": items, "agenda": agenda, "projects": projects, "goals": goals]
    let bytes = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
    guard bytes.count <= Files.limit else { throw PlannerError("Mobile snapshot exceeds 12 MB.") }
    return bytes
  }
}

// The mobile protocol only exposes editable calendar fields. Notes, alerts and
// other private metadata stay on the Mac when an event is edited.
extension PhoneLink {
  private static func planStamp(_ goal: Goal) -> String {
    let values = [goal.title, goal.metric.rawValue, String(goal.hours), goal.projectID?.uuidString ?? "",
      String(goal.start.timeIntervalSince1970), String(describing: goal.due?.timeIntervalSince1970)]
    return String(decoding: (try? JSONEncoder().encode(values + goal.steps.map { $0.uuidString }.sorted())) ?? Data(), as: UTF8.self)
  }
  private static func planStamp(_ project: Project) -> String {
    let fields = [project.title, String(project.weekly), String(project.estimate),
      String(describing: project.due?.timeIntervalSince1970), project.book?.id ?? ""]
    return String(decoding: (try? JSONEncoder().encode(fields)) ?? Data(), as: UTF8.self)
  }
  private struct PlanEdit: Decodable {
    let stamp, start, due: String?
    let steps: [UUID]?
    let estimate: Double?
    let detach: Bool?
  }
  private static func planningEdit(_ op: PhoneOperation, in a: inout Archive) throws {
    let edit = try JSONDecoder().decode(PlanEdit.self, from: Data((op.payload ?? "").utf8))
    let conflict = PlannerError("목표나 프로젝트가 변경되었습니다. 먼저 동기화하세요.")
    func date(_ raw: String) throws -> Date {
      let bits = raw.split(separator: "-").compactMap { Int($0) }
      guard bits.count == 3, (1900...2200).contains(bits[0]), (1...12).contains(bits[1]), (1...31).contains(bits[2]),
        let result = Dates.local.date(from: DateComponents(year:bits[0],month:bits[1],day:bits[2])),
        civil(result,Dates.local) == raw else { throw conflict }
      return result
    }
    if op.action == "projectPlan" {
      guard let i = a.projects.firstIndex(where: { $0.id == op.item }), planStamp(a.projects[i]) == edit.stamp,
        let estimate = edit.estimate else { throw conflict }
      if edit.detach == true {
        guard a.clock?.projectID != op.item else { throw PlannerError("먼저 집중 기록을 저장하세요.") }
        a.projects[i].book = nil
      }
      a.projects[i].estimate = estimate
      a.projects[i].due = try edit.due.map(date)
      return
    }
    var goals = a.goals ?? []
    let index = goals.firstIndex { $0.id == (op.item ?? op.id) }
    if let index {
      guard op.item != nil, planStamp(goals[index]) == edit.stamp else { throw conflict }
    } else if op.item != nil { throw conflict }
    if op.action == "removeGoal" {
      guard let index else { throw conflict }
      goals.remove(at:index); a.goals = goals; return
    }
    guard let title = op.title, let start = edit.start else { throw conflict }
    var goal = Goal()
    goal.id = op.item ?? op.id; goal.title = title; goal.start = try date(start)
    goal.due = try edit.due.map(date)
    if let steps = edit.steps {
      guard !steps.isEmpty else { throw conflict }
      goal.metric = .checklist; goal.steps = Set(steps)
    } else {
      guard let hours = op.hours else { throw conflict }
      goal.hours = hours; goal.projectID = op.project
    }
    if let index { goals[index] = goal } else { goals.append(goal) }
    a.goals = goals
  }

  private struct CalendarEdit: Decodable {
    let stamp: String?
    let details: Details?
    let excluded: [String]?
    struct Details: Decodable {
      let prior: String?
      let task, countdown: Bool
      let color: String?
      let priority: Priority
      let estimate: Double
      let project: UUID?
    }
    let first, last, until, frequency, zone: String?
    let begin, finish: Double?
    let allDay, metadataOnly: Bool?
  }

  // Older Android edits have no details block and must preserve the Mac-only fields.
  private static func detailStamp(_ e: Entry) throws -> String {
    let fields = [e.color ?? "", e.priority.rawValue, String(e.estimate), e.projectID?.uuidString ?? "",
      String(e.isTask == true), String(e.countdown == true)]
    return String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
  }

  private static func deletionStamp(_ row: DeletedEntry) throws -> String {
    // Stable across backup replay, even if the replay happens on a different date.
    if let id = row.mobileDeletionID { return id.uuidString }
    return try stamp(row.item, deleted: row.deleted)
  }

  private static func stamp(_ e: Entry, deleted: Date? = nil) throws -> String {
    let fields = [e.title, e.category.rawValue, e.status.rawValue, e.frequency.rawValue, e.zone,
      String(e.allDay), String(describing: e.start?.timeIntervalSince1970),
      String(describing: e.end?.timeIntervalSince1970), String(describing: e.repeatUntil?.timeIntervalSince1970),
      String(describing: deleted?.timeIntervalSince1970), String(describing: e.excludedDays?.sorted())]
    return String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
  }

  private static func calendarEdit(_ op: PhoneOperation, in a: inout Archive) throws {
    let edit = try JSONDecoder().decode(CalendarEdit.self, from: Data((op.payload ?? "").utf8))
    let conflict = PlannerError("Mac에서 일정이 변경됐습니다. 최신 일정을 확인하세요.")
    let invalid = PlannerError("날짜, 시간, 반복 범위를 확인하세요.")
    if op.action == "restore" {
      guard let row = a.trash?.first(where: { $0.id == op.item }),
        try deletionStamp(row) == edit.stamp else { throw conflict }
      try Store.recover(row, in: &a)
      return
    }
    var e = Entry()
    var index = a.entries.firstIndex { $0.id == op.item }
    if op.action == "schedule" {
      guard op.item == nil else { throw invalid }
      e.id = op.id
    } else {
      guard let index, try stamp(a.entries[index]) == edit.stamp else { throw conflict }
      e = a.entries[index]
      if op.action == "trash" {
        _ = try Store.moveToTrash(e, in: &a, mobileID: op.id)
        return
      }
    }
    guard let title = op.title, let category = op.category, let allDay = edit.allDay,
      let zone = TimeZone(identifier: edit.zone ?? ""), let frequency = Frequency(rawValue: edit.frequency ?? "")
    else { throw invalid }
    let c = Dates.calendar(zone)
    func day(_ raw: String) throws -> Date {
      let parts = raw.split(separator: "-").compactMap { Int($0) }
      guard raw.count == 10, parts.count == 3, (1900...2200).contains(parts[0]),
        (1...12).contains(parts[1]), (1...31).contains(parts[2]),
        let date = c.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
        civil(date,c) == raw else { throw invalid }
      return date
    }
    if op.action == "detach" {
      guard let i = index, let raw = op.day, e.frequency != .none, frequency == .none,
        edit.first != nil, edit.until == nil, edit.metadataOnly != true, edit.excluded == nil,
        let seriesZone = TimeZone(identifier: e.zone), try detailStamp(e) == edit.details?.prior,
        !a.entries.contains(where: { $0.id == op.id }) else { throw conflict }
      let series = Dates.calendar(seriesZone)
      let target = Dates.civil(try day(raw), from: c, to: series)
      guard civil(target,series) == raw, let occurrence = Layout.occurrences(
        e, from: target, to: Dates.add(1, to: target, in: series), in: series,
        firstMatch: { series.isDate($0.start, inSameDayAs: target) }).first else { throw conflict }
      // Both mutations are applied to the same validated archive copy.
      if a.entries[i].excludedDays == nil { a.entries[i].excludedDays = [] }
      a.entries[i].excludedDays?.insert(series.startOfDay(for: target))
      e = occurrence.detached()
      e.id = op.id
      index = nil
    }
    e.title = title
    e.category = category
    if let details = edit.details {
      if index != nil, try detailStamp(e) != details.prior { throw conflict }
      e.isTask = details.task
      e.countdown = details.countdown && edit.first != nil && frequency == .none
      e.color = details.color
      e.priority = details.priority
      e.estimate = details.estimate
      e.projectID = details.project
    }
    if let excluded = edit.excluded {
      guard let index, e.frequency != .none, edit.metadataOnly == true, e.zone == zone.identifier,
        excluded.count <= 10000, a.entries[index].frequency == frequency else { throw invalid }
      e.excludedDays = excluded.isEmpty ? nil : Set(try excluded.map(day))
    }
    if edit.metadataOnly == true, let index {
      a.entries[index] = e
      return
    }
    e.allDay = allDay
    e.zone = zone.identifier
    e.frequency = frequency
    e.repeatUntil = try edit.until.map(day)
    if frequency == .none { e.repeatUntil = nil }
    if let first = edit.first {
      let start = try day(first), end = try day(edit.last ?? first)
      if allDay { e.start = start; e.end = end }
      else {
        guard let begin = edit.begin, let finish = edit.finish, begin < finish,
          (-3_000_000_000...7_500_000_000).contains(begin),
          (-3_000_000_000...7_500_000_000).contains(finish) else { throw invalid }
        e.start = Date(timeIntervalSince1970: begin)
        e.end = Date(timeIntervalSince1970: finish)
        guard c.isDate(start, inSameDayAs: e.start!), c.isDate(end, inSameDayAs: e.end!) else { throw invalid }
      }
      if e.status == .unscheduled { e.status = .confirmed }
      if e.beforeCompletion == .unscheduled { e.beforeCompletion = .confirmed }
    } else {
      guard allDay, frequency == .none else { throw invalid }
      e.start = nil; e.end = nil
      if e.status == .completed { e.beforeCompletion = .unscheduled }
      else if e.status != .cancelled { e.status = .unscheduled }
    }
    if let index {
      let old = a.entries[index]
      if old.excludedDays != nil && (old.frequency != frequency || old.start != e.start || old.zone != e.zone) {
        throw PlannerError("제외된 회차가 있는 반복 일정은 Mac에서 이동하세요.")
      }
      a.entries[index] = e
    } else { a.entries.append(e) }
  }
}
