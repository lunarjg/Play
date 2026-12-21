import Foundation

enum TaskBucket: String, CaseIterable {
  case overdue = "기한 지남"
  case today = "오늘"
  case undated = "날짜 미정"

  static func classify(_ due: Date?, on day: Date, in c: Calendar = Dates.local) -> Self? {
    guard let due else { return .undated }
    let start = c.startOfDay(for: day)
    if due < start { return .overdue }
    return due < Dates.add(1, to: start, in: c) ? .today : nil
  }

  // All-day Apple deadlines are floating civil dates, even when the source
  // calendar carries a time zone. Timed deadlines represent actual instants.
  static func deadline(_ value: DateComponents?, in c: Calendar = Dates.local) -> Date? {
    guard var parts = value else { return nil }
    var calendar = parts.calendar ?? c
    if parts.hour == nil || parts.timeZone == nil {
      calendar.timeZone = c.timeZone
      parts.calendar = calendar
      parts.timeZone = c.timeZone
    }
    return calendar.date(from: parts)
  }
}

struct LocalTodayTask: Identifiable {
  let entry: Entry
  let occurrence: Occurrence?
  let due: Date?
  let bucket: TaskBucket
  var id: String { occurrence?.id ?? entry.id.uuidString }

  static func make(_ entries: [Entry], on day: Date, in c: Calendar = Dates.local) -> [Self] {
    let start = c.startOfDay(for: day)
    let end = Dates.add(1, to: start, in: c)
    var result = [Self]()
    for e in entries where e.isTask == true && e.status != .completed && e.status != .cancelled {
      if e.frequency != .none {
        // Never synthesize a backlog for every past day in an open-ended series.
        for o in Layout.occurrences(e, from: start, to: end, in: c) where o.start >= start {
          result.append(Self(entry: e, occurrence: o, due: o.start, bucket: .today))
        }
      } else {
        let due = e.start.map { date in
          e.allDay ? Dates.civil(date, from: Dates.calendar(TimeZone(identifier: e.zone) ?? .current),
            to: c) : date
        }
        if let bucket = TaskBucket.classify(due, on: start, in: c) {
          result.append(Self(entry: e, occurrence: nil, due: due, bucket: bucket))
        }
      }
    }
    return result
  }

  func complete(in store: Store) -> Bool {
    var item = occurrence?.detached() ?? entry
    item.setTaskCompleted(true)
    if let occurrence { return store.changeOccurrence(occurrence, to: item) }
    return store.save(item, replacing: entry)
  }
}
