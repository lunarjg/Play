import Foundation

enum Dates {
  static func calendar(_ zone: TimeZone = .current) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = zone
    c.firstWeekday = 2
    return c
  }
  static var local: Calendar { calendar() }
  static func add(_ n: Int, to date: Date, in c: Calendar = local) -> Date {
    c.date(byAdding: .day, value: n, to: date)!
  }
  static func day(_ y: Int, _ m: Int, _ d: Int, in c: Calendar = local) -> Date {
    c.date(from: DateComponents(year: y, month: m, day: d))!
  }
  static func days(_ a: Date, _ b: Date, in c: Calendar = local) -> Int {
    c.dateComponents([.day], from: c.startOfDay(for: a), to: c.startOfDay(for: b)).day!
  }
  static func civil(_ date: Date, from source: Calendar, to destination: Calendar) -> Date {
    destination.date(from: source.dateComponents([.year, .month, .day], from: date))!
  }
  static let sundayKey = "sundayFirst"
  static func displayCalendar(sundayFirst: Bool, zone: TimeZone = .current) -> Calendar {
    var c = calendar(zone)
    c.firstWeekday = sundayFirst ? 1 : 2
    return c
  }
  static var display: Calendar {
    displayCalendar(sundayFirst: UserDefaults.standard.bool(forKey: sundayKey))
  }
  static func weekdayLabels(from first: Date, in c: Calendar = local, english: Bool = false) -> [String] {
    let labels = english ? ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"] : ["일", "월", "화", "수", "목", "금", "토"]
    let start = c.component(.weekday, from: first) - 1
    return (0..<7).map { labels[(start + $0) % 7] }
  }
  static func week(_ date: Date, in c: Calendar = display) -> Date {
    add(-((c.component(.weekday, from: date) - c.firstWeekday + 7) % 7), to: c.startOfDay(for: date), in: c)
  }
  static func weeks(_ date: Date, weekly: Bool, in c: Calendar = display) -> [Date] {
    if weekly { return [week(date, in: c)] }
    let month = c.dateInterval(of: .month, for: date)!
    var row = week(month.start, in: c)
    var rows: [Date] = []
    while row < month.end {
      rows.append(row)
      row = add(7, to: row, in: c)
    }
    return rows
  }
}
extension Entry {
  // All-day events retain the date in the calendar where they were created.
  func displayedStart(in view: Calendar = Dates.local) -> Date? {
    guard let start else { return nil }
    guard allDay else { return start }
    return Dates.civil(start, from: Dates.calendar(TimeZone(identifier: zone) ?? .current), to: view)
  }
}

struct Occurrence: Identifiable {
  var item: Entry, start: Date, end: Date, externalID: String? = nil
  var seriesStart: Date?
  func detached() -> Entry {
    var copy = item
    copy.id = UUID()
    copy.frequency = .none
    copy.repeatUntil = nil
    copy.excludedDays = nil
    copy.start = seriesStart ?? start
    if item.allDay, let a = item.start, let b = item.end {
      let c = Dates.calendar(TimeZone(identifier: item.zone) ?? .current)
      copy.end = Dates.add(Dates.days(a, b, in: c), to: copy.start!, in: c)
    } else {
      copy.end = end
    }
    return copy
  }
  var externalModified: Date? = nil, externalWritable = false, externalSource = ""
  var id: String {
    (externalID ?? item.id.uuidString) + String(start.timeIntervalSinceReferenceDate)
  }
  func lastDay(in c: Calendar) -> Date {
    c.startOfDay(for: item.allDay || end <= start ? end : end.addingTimeInterval(-0.001))
  }
}
struct Span: Identifiable {
  let occurrence: Occurrence, column: Int, length: Int, lane: Int
  var id: String { occurrence.id }
}
enum Layout {
  static func occurrences(
    _ e: Entry, from lower: Date, to upper: Date, in view: Calendar = Dates.local,
    firstMatch: ((Occurrence) -> Bool)? = nil
  ) -> [Occurrence] {
    guard let anchor = e.start, let finish = e.end, e.status != .unscheduled, lower < upper else {
      return []
    }
    let c = Dates.calendar(TimeZone(identifier: e.zone) ?? .current)
    let span = Dates.days(anchor, finish, in: c)
    let search = Dates.add(-span - 2, to: lower, in: view)
    let component: Calendar.Component
    switch e.frequency {
    case .daily, .none: component = .day
    case .weekly: component = .weekOfYear
    case .monthly: component = .month
    case .yearly: component = .year
    }
    var i =
      e.frequency == .none
      ? 0
      : max(
        0, (c.dateComponents([component], from: anchor, to: search).value(for: component) ?? 0) - 1)
    var result: [Occurrence] = []
    while let start = c.date(byAdding: component, value: i, to: anchor) {
      let displayed = e.allDay ? Dates.civil(start, from: c, to: view) : start
      if displayed >= upper
        || e.repeatUntil.map({ c.startOfDay(for: start) > c.startOfDay(for: $0) }) == true
      {
        break
      }
      // Jan 31 and Feb 29 skip months/years without that civil date.
      if ![Frequency.monthly, .yearly].contains(e.frequency)
        || c.component(.day, from: start) == c.component(.day, from: anchor)
      {
        let end =
          e.allDay
          ? Dates.add(span, to: displayed, in: view)
          : displayed.addingTimeInterval(finish.timeIntervalSince(anchor))
        let o = Occurrence(item: e, start: displayed, end: end,
          seriesStart: e.frequency == .none ? nil : start)
        if o.lastDay(in: view) >= view.startOfDay(for: lower),
          e.excludedDays?.contains(c.startOfDay(for: start)) != true {
          if let firstMatch {
            if firstMatch(o) { return [o] }
          } else { result.append(o) }
        }
      }
      if e.frequency == .none { break }
      i += 1
    }
    return result
  }
  static func lanes(_ items: [Occurrence], week: Date, in c: Calendar = Dates.local) -> [Span] {
    let nextWeek = Dates.add(7, to: week, in: c)
    let sorted = items.filter { $0.start < nextWeek && $0.lastDay(in: c) >= week }.sorted { a, b in
      if a.item.allDay != b.item.allDay { return a.item.allDay }
      if a.start != b.start { return a.start < b.start }
      if a.end != b.end { return a.end > b.end }
      return a.id < b.id
    }
    var masks: [Int] = []
    var result: [Span] = []
    var firstCandidate: [Int: Int] = [:]
    for o in sorted {
      let first = max(0, Dates.days(week, o.start, in: c))
      let last = min(6, Dates.days(week, o.lastDay(in: c), in: c))
      guard first <= last else { continue }
      let length = last - first + 1
      let bits = ((1 << length) - 1) << first
      var lane = firstCandidate[bits, default: 0]
      while lane < masks.count && masks[lane] & bits != 0 { lane += 1 }
      firstCandidate[bits] = lane + 1
      if lane == masks.count { masks.append(0) }
      masks[lane] |= bits
      result.append(Span(occurrence: o, column: first, length: length, lane: lane))
    }
    return result
  }
  static func move(
    _ e: inout Entry, from occurrence: Date?, to day: Date, in view: Calendar = Dates.local
  ) {
    let c = Dates.calendar(TimeZone(identifier: e.zone) ?? .current)
    if let a = e.start, let b = e.end {
      let origin = occurrence ?? (e.allDay ? Dates.civil(a, from: c, to: view) : a)
      let delta = Dates.days(origin, day, in: view)
      let next = Dates.add(delta, to: a, in: c)
      e.start = next
      e.end =
        e.allDay ? Dates.add(delta, to: b, in: c) : next.addingTimeInterval(b.timeIntervalSince(a))
      if let until = e.repeatUntil { e.repeatUntil = Dates.add(delta, to: until, in: c) }
    } else {
      e.start = Dates.civil(day, from: view, to: c)
      e.end = e.start
      e.allDay = true
      e.status = .tentative
    }
  }
}
