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
