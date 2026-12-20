import Foundation

extension WidgetAgenda {
  static func make(_ entries: [Entry], on date: Date, in calendar: Calendar = Dates.local) -> Self {
    let day = calendar.startOfDay(for: date)
    let end = Dates.add(1, to: day, in: calendar)
    var events: [Row] = []
    var tasks: [Row] = []
    for entry in entries where entry.status != .completed && entry.status != .cancelled {
      let occurrence = Layout.occurrences(entry, from: day, to: end, in: calendar).first
      let isTask = entry.isTask == true
      let due = entry.start.map { start in
        entry.allDay
          ? Dates.civil(start, from: Dates.calendar(TimeZone(identifier: entry.zone) ?? .current), to: calendar)
          : start
      }
      let overdue = entry.frequency == .none && (due ?? .distantFuture) < day
      guard occurrence != nil || (isTask && (entry.start == nil || overdue)) else { continue }
      let time = entry.allDay ? nil : (occurrence?.start ?? entry.start)
      let row = Row(id: entry.id, title: String(entry.title.prefix(80)), time: time)
      if isTask { tasks.append(row) } else { events.append(row) }
    }
    func first(_ rows: [Row]) -> [Row] {
      Array(rows.sorted { ($0.time ?? day, $0.title) < ($1.time ?? day, $1.title) }.prefix(4))
    }
    return Self(day: day, events: first(events), tasks: first(tasks))
  }
}

extension WidgetMonth {
  static func make(_ entries: [Entry], around now: Date, in calendar: Calendar = Dates.local,
    forPanel: Bool = false, external: [Occurrence] = []
  ) -> [Self] {
    let limit = forPanel ? 8 : 3
    guard let first = calendar.dateInterval(of: .month, for: now),
      let second = calendar.dateInterval(of: .month, for: first.end) else { return [] }
    // Expand each series once across both months. A multi-day event occupies every covered date.
    var days: [Date: Day] = [:]
    var occurrences = entries.filter { $0.status != .cancelled && $0.status != .completed }
      .flatMap { Layout.occurrences($0, from: first.start, to: second.end, in: calendar) }
    // EventKit titles stay in memory and must never enter the shared widget file.
    if forPanel {
      var seen = Set<String>()
      for event in external where event.item.status != .cancelled && event.item.status != .completed {
        guard let key = event.externalID, seen.insert(key).inserted else { continue }
        occurrences.append(event)
      }
    }
    occurrences.sort {
        if $0.item.allDay != $1.item.allDay { return $0.item.allDay }
        if $0.start != $1.start { return $0.start < $1.start }
        return $0.item.title < $1.item.title
      }
    for occurrence in occurrences {
      let entry = occurrence.item
      var title = String(entry.title.prefix(24)).trimmingCharacters(in: .whitespacesAndNewlines)
      while title.utf8.count > 96 { title.removeLast() }
      let item = Item(title: title.isEmpty ? "제목 없음" : title, task: entry.isTask == true)
      var day = max(first.start, calendar.startOfDay(for: occurrence.start))
      let last = occurrence.lastDay(in: calendar)
      while day <= last && day < second.end {
        let prior = days[day] ?? Day(count: 0, items: [])
        days[day] = Day(count: prior.count + 1, items: prior.items.count < limit ? prior.items + [item] : prior.items)
        day = calendar.startOfDay(for: Dates.add(1, to: day, in: calendar))
      }
    }
    return [first, second].map { interval in
      var page: [Int: Day] = [:]
      for (date, rows) in days where date >= interval.start && date < interval.end {
        page[calendar.component(.day, from: date)] = rows
      }
      return Self(year: calendar.component(.year, from: interval.start),
        month: calendar.component(.month, from: interval.start), days: page)
    }
  }
}
