import Foundation

enum QuickSchedule {
  // Only consume a date/time at the start and a duration at the end.
  static func parse(_ input: String, base: Date, now: Date = Date(), in c: Calendar = Dates.display) throws -> Entry {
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
    var weekly = false
    if let m = try take(#"^(오늘|내일|모레)(?=\s|$)"#) {
      day = Dates.add(m[1] == "오늘" ? 0 : m[1] == "내일" ? 1 : 2, to: c.startOfDay(for: now), in: c)
    } else if let m = try take(#"^(이번\s*주|다음\s*주|매주)?\s*([일월화수목금토])요일(?=\s|$)"#) {
      let names = ["일", "월", "화", "수", "목", "금", "토"]
      guard let index = names.firstIndex(of: m[2]) else { throw PlannerError("요일을 확인하세요.") }
      let weekday = index + 1
      weekly = m[1] == "매주"
      if weekly || m[1].isEmpty {
        let delta = (weekday - c.component(.weekday, from: day) + 7) % 7
        day = Dates.add(delta, to: day, in: c)
      } else {
        let offset = (weekday - c.firstWeekday + 7) % 7
        day = Dates.add(offset + (m[1].hasPrefix("다음") ? 7 : 0), to: Dates.week(now, in: c), in: c)
      }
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
    if weekly { draft.frequency = .weekly }
    let clock = #"^(오전|오후)?\s*([0-9]{1,2})(?:시(?:\s*([0-9]{1,2})분|\s*(반))?|:([0-9]{2}))"#
    func minutes(_ m: [String], after first: Int? = nil) throws -> Int {
      var hour = Int(m[2]) ?? 24
      let minute = Int(m[3]) ?? Int(m[5]) ?? (m[4].isEmpty ? 0 : 30)
      if !m[1].isEmpty {
        guard (1...12).contains(hour) else { throw PlannerError("오전·오후에는 1~12시를 입력하세요.") }
        hour = hour % 12 + (m[1] == "오후" ? 12 : 0)
      } else if let first, m[5].isEmpty, (1...12).contains(hour) {
        // When only the start has 오전/오후, use the next matching 12-hour clock time.
        let halfDay = hour % 12 * 60 + minute
        hour = halfDay < first && first <= halfDay + 720 ? hour % 12 + 12 : hour % 12
      }
      guard hour < 24, minute < 60 else { throw PlannerError("시각을 확인하세요.") }
      return hour * 60 + minute
    }
    func time(_ value: Int, on date: Date) throws -> Date {
      guard let result = c.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: date),
        c.isDate(result, inSameDayAs: date), c.component(.hour, from: result) == value / 60,
        c.component(.minute, from: result) == value % 60 else { throw PlannerError("시각을 확인하세요.") }
      return result
    }
    if let m = try take(clock + #"(?=\s|$|부터|[~～–-])"#) {
      let first = try minutes(m)
      let start = try time(first, on: day)
      draft.allDay = false
      draft.start = start
      if try take(#"^(?:부터|[~～–-])"#) != nil {
        guard let last = try take(clock + #"(?:\s*까지)?(?=\s|$)"#) else {
          throw PlannerError("종료 시각을 입력하세요. 예: 14:00~16:30 수업")
        }
        let finish = try minutes(last, after: m[1].isEmpty ? nil : first)
        guard finish != first else { throw PlannerError("시작과 종료 시각이 같습니다.") }
        draft.end = try time(finish, on: finish < first ? Dates.add(1, to: day, in: c) : day)
      } else {
        var length = 60
        if let duration = try take(#"(?:^|\s)(?:([0-9]{1,3})시간(?:\s*([0-9]{1,2})분)?|([0-9]{1,4})분)$"#) {
          length = (Int(duration[1]) ?? 0) * 60 + (Int(duration[2]) ?? Int(duration[3]) ?? 0)
          guard length > 0 else { throw PlannerError("소요 시간은 1분 이상이어야 합니다.") }
        }
        draft.end = start.addingTimeInterval(Double(length) * 60)
      }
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
  struct Conflict {
    let title: String
    let time: Date
  }
  static let horizon = 90

  private static func active(_ e: Entry) -> Bool {
    !e.allDay && (e.status == .confirmed || e.status == .tentative)
  }

  // Work in the editor's time zone and keep elapsed duration intact.
  static func alternatives(for draft: Entry, replacing original: Occurrence?,
                           entries: [Entry], external: [Occurrence], now: Date = Date()) -> [DateInterval] {
    guard active(draft), draft.frequency == .none, let start = draft.start, let end = draft.end,
      start < end, let zone = TimeZone(identifier: draft.zone) else { return [] }
    let c = Dates.calendar(zone)
    guard let opening = c.date(bySettingHour: 8, minute: 0, second: 0, of: start),
      let closing = c.date(bySettingHour: 23, minute: 0, second: 0, of: start),
      c.isDate(opening, inSameDayAs: start), c.isDate(closing, inSameDayAs: start) else { return [] }
    let length = end.timeIntervalSince(start)
    let earliest = max(now, opening)
    guard earliest.addingTimeInterval(length) <= closing else { return [] }

    var busy: [DateInterval] = []
    func block(_ event: Occurrence) {
      guard event.id != original?.id, event.start < closing, event.end > earliest,
        event.end > event.start else { return }
      busy.append(DateInterval(start: event.start, end: event.end))
    }
    for item in entries where active(item) && item.id != draft.id {
      guard let a = item.start, let b = item.end, a < closing else { continue }
      if item.frequency == .none {
        block(Occurrence(item: item, start: a, end: b))
      } else {
        Layout.occurrences(item, from: earliest, to: closing, in: c).forEach(block)
      }
    }
    for event in external where active(event.item) { block(event) }
    busy.sort { $0.start < $1.start }

    // Scan once. Adjacent intervals may touch without conflicting.
    var candidates: [Date] = []
    var index = 0
    var time = opening
    while time.addingTimeInterval(length) <= closing {
      while index < busy.count && busy[index].end <= time { index += 1 }
      if time >= earliest, time != start,
         index == busy.count || busy[index].start >= time.addingTimeInterval(length) {
        candidates.append(time)
      }
      time = time.addingTimeInterval(15 * 60)
    }
    candidates.sort {
      let a = abs($0.timeIntervalSince(start)), b = abs($1.timeIntervalSince(start))
      return a == b ? $0 > $1 : a < b
    }
    var choices: [DateInterval] = []
    for candidate in candidates {
      if choices.allSatisfy({ abs($0.start.timeIntervalSince(candidate)) >= min(length, 3600) }) {
        choices.append(DateInterval(start: candidate, duration: length))
        if choices.count == 3 { break }
      }
    }
    return choices
  }

  // Report the first intersection per existing entry, even when both schedules repeat.
  static func conflicts(for draft: Entry, replacing original: Occurrence?, entries: [Entry],
                        external: [Occurrence], in c: Calendar = Dates.local, now: Date = Date()) -> [Conflict] {
    guard active(draft), let start = draft.start, let end = draft.end, end > start else { return [] }
    let slots: [Occurrence]
    if draft.frequency == .none {
      slots = [Occurrence(item: draft, start: start, end: end)]
    } else {
      let from = c.startOfDay(for: max(start, now))
      let until = Dates.add(horizon, to: from, in: c)
      slots = Layout.occurrences(draft, from: from, to: until, in: c)
    }
    guard let lower = slots.first?.start, let upper = slots.last?.end else { return [] }
    // Repetitions have equal duration and increasing end times.
    func intersection(_ event: Occurrence) -> Date? {
      guard event.start < upper, event.end > lower, event.id != original?.id else { return nil }
      var left = 0, right = slots.count
      while left < right {
        let mid = (left + right) / 2
        if slots[mid].end <= event.start { left = mid + 1 } else { right = mid }
      }
      guard left < slots.count, slots[left].start < event.end else { return nil }
      return max(slots[left].start, event.start)
    }
    var result: [Conflict] = []
    for e in entries where active(e) && e.id != draft.id {
      guard let a = e.start, let b = e.end, a < upper else { continue }
      let match: Occurrence?
      if e.frequency == .none {
        match = Occurrence(item: e, start: a, end: b)
      } else {
        match = Layout.occurrences(e, from: lower, to: upper, in: c, firstMatch: { intersection($0) != nil }).first
      }
      if let match, let time = intersection(match) {
        result.append(Conflict(title: e.title, time: time))
      }
    }
    for event in external where active(event.item) {
      if let time = intersection(event) { result.append(Conflict(title: event.item.title, time: time)) }
    }
    return result.sorted { ($0.time, $0.title) < ($1.time, $1.title) }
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
