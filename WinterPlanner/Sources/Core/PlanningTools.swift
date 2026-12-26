import Foundation

enum QuickSchedule {
  // Only consume a date/time at the start and a duration at the end.
  static func parse(_ input: String, base: Date, now: Date = Date(), in c: Calendar = Dates.local) throws -> Entry {
    var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    func take(_ pattern: String) throws -> [String]? {
      let regex = try NSRegularExpression(pattern: pattern)
      let value = text as NSString
      guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: value.length)) else { return nil }
      text = value.replacingCharacters(in: match.range, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
      return (0..<match.numberOfRanges).map {
        let r = match.range(at: $0)
        return r.location == NSNotFound ? "" : value.substring(with: r)
      }
    }
    var day = c.startOfDay(for: base)
    if let m = try take(#"^(오늘|내일|모레)(?=\s|$)"#) {
      day = Dates.add(m[1] == "오늘" ? 0 : m[1] == "내일" ? 1 : 2, to: c.startOfDay(for: now), in: c)
    } else if let m = try take(#"^(?:([0-9]{4})년\s*)?([0-9]{1,2})월\s*([0-9]{1,2})일(?=\s|$)"#) {
      let year = Int(m[1]) ?? c.component(.year, from: base)
      let parts = DateComponents(year: year, month: Int(m[2]), day: Int(m[3]))
      guard parts.isValidDate(in: c), let date = c.date(from: parts) else { throw PlannerError("날짜를 확인하세요.") }
      day = date
    }
    var draft = Entry()
    draft.zone = c.timeZone.identifier
    draft.start = day
    draft.end = day
    if let m = try take(#"^(오전|오후)?\s*([0-9]{1,2})(?:시(?:\s*([0-9]{1,2})분|\s*(반))?|:([0-9]{2}))(?=\s|$)"#) {
      var hour = Int(m[2]) ?? 24
      let minute = Int(m[3]) ?? Int(m[5]) ?? (m[4].isEmpty ? 0 : 30)
      if !m[1].isEmpty {
        guard (1...12).contains(hour) else { throw PlannerError("오전·오후에는 1~12시를 입력하세요.") }
        hour = hour % 12 + (m[1] == "오후" ? 12 : 0)
      }
      guard hour < 24, minute < 60,
        let start = c.date(bySettingHour: hour, minute: minute, second: 0, of: day),
        c.isDate(start, inSameDayAs: day), c.component(.hour, from: start) == hour,
        c.component(.minute, from: start) == minute else { throw PlannerError("시각을 확인하세요.") }
      var length = 60
      if let duration = try take(#"(?:^|\s)(?:([0-9]{1,3})시간(?:\s*([0-9]{1,2})분)?|([0-9]{1,4})분)$"#) {
        length = (Int(duration[1]) ?? 0) * 60 + (Int(duration[2]) ?? Int(duration[3]) ?? 0)
        guard length > 0 else { throw PlannerError("소요 시간은 1분 이상이어야 합니다.") }
      }
      draft.allDay = false
      draft.start = start
      draft.end = start.addingTimeInterval(Double(length) * 60)
    }
    guard !text.isEmpty, text.count <= 500 else { throw PlannerError("일정 제목을 1~500자로 입력하세요.") }
    draft.title = text
    return draft
  }
}

struct ScheduleTemplate: Codable, Identifiable {
  static let key = "plannerScheduleTemplates"
  let id: UUID
  let sample: Entry

  init(_ entry: Entry) throws {
    guard let start = entry.start, let end = entry.end, entry.allDay ? end >= start : end > start,
      entry.status != .unscheduled, !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      entry.title.count <= 500, entry.notes.count <= 100000 else {
      throw PlannerError("템플릿의 제목과 시작·종료 날짜를 확인하세요.")
    }
    id = UUID()
    var copy = entry
    copy.id = id
    copy.status = .confirmed
    copy.beforeCompletion = nil
    copy.frequency = .none
    copy.repeatUntil = nil
    copy.excludedDays = nil
    copy.countdown = nil
    sample = copy
  }

  func draft(on day: Date, projects: [Project], in c: Calendar = Dates.local) throws -> Entry {
    guard let start = sample.start, let end = sample.end else { throw PlannerError("저장한 시간이 없습니다.") }
    let source = Dates.calendar(TimeZone(identifier: sample.zone) ?? c.timeZone)
    var e = sample
    e.id = UUID()
    e.zone = c.timeZone.identifier
    if !projects.contains(where: { $0.id == e.projectID }) { e.projectID = nil }
    let target = c.startOfDay(for: day)
    if e.allDay {
      e.start = target
      e.end = Dates.add(Dates.days(start, end, in: source), to: target, in: c)
    } else {
      let h = source.component(.hour, from: start), m = source.component(.minute, from: start)
      guard let date = c.date(bySettingHour: h, minute: m, second: 0, of: target),
        c.isDate(date, inSameDayAs: target), c.component(.hour, from: date) == h,
        c.component(.minute, from: date) == m else { throw PlannerError("선택한 날에는 해당 시각이 없습니다.") }
      e.start = date
      e.end = date.addingTimeInterval(end.timeIntervalSince(start))
    }
    return e
  }

  static func read(_ data: Data) throws -> [Self] {
    if data.isEmpty { return [] }
    return try JSONDecoder().decode([Self].self, from: data)
  }
}

enum ScheduleOverlap {
  static func titles(for draft: Entry, replacing original: Occurrence?, entries: [Entry],
                     external: [Occurrence], in c: Calendar = Dates.local) -> [String] {
    func active(_ e: Entry) -> Bool {
      !e.allDay && (e.status == .confirmed || e.status == .tentative)
    }
    guard active(draft), let start = draft.start, let end = draft.end, end > start else { return [] }
    func overlaps(_ o: Occurrence) -> Bool {
      active(o.item) && o.start < end && start < o.end && o.id != original?.id
    }
    var titles: [String] = []
    for e in entries where active(e) && e.id != draft.id {
      guard let a = e.start, let b = e.end, a < end else { continue }
      if e.frequency == .none {
        if b > start { titles.append(e.title) }
      } else if !Layout.occurrences(e, from: start, to: end, in: c, firstMatch: overlaps).isEmpty {
        titles.append(e.title)
      }
    }
    titles += external.filter(overlaps).map { $0.item.title }
    return titles
  }
}

struct Countdown: Identifiable {
  let entry: Entry
  let start: Date
  let days: Int
  var id: UUID { entry.id }
  var label: String { days == 0 ? "D-Day" : "D-\(days)" }

  static func upcoming(_ entries: [Entry], today: Date, in c: Calendar = Dates.local) -> [Self] {
    entries.compactMap { entry -> Self? in
      guard entry.countdown == true, entry.frequency == .none,
        entry.status == .confirmed || entry.status == .tentative,
        let start = entry.displayedStart(in: c) else { return nil }
      let days = Dates.days(today, start, in: c)
      return days < 0 ? nil : Self(entry: entry, start: start, days: days)
    }.sorted { ($0.start, $0.entry.title) < ($1.start, $1.entry.title) }
  }
}
