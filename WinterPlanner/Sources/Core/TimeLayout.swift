import Foundation

struct TimeBlock: Identifiable {
  let event: Occurrence
  let top: Int, bottom: Int
  var lane = 0, width = 1
  var id: String { event.id }
}

extension Layout {
  // A fixed wall-clock grid keeps local hours aligned even on DST transition days.
  static func timed(_ items: [Occurrence], day: Date, in c: Calendar = Dates.local) -> [TimeBlock] {
    let next = Dates.add(1, to: day, in: c)
    func minute(_ date: Date) -> Int {
      c.component(.hour, from: date) * 60 + c.component(.minute, from: date)
    }
    var blocks = [TimeBlock]()
    for o in items where !o.item.allDay && o.start < next && o.end > day {
      let start = o.start <= day ? 0 : minute(o.start)
      let end = o.end >= next ? 1440 : minute(o.end)
      // Include the minimum clickable height in collision detection.
      let top = min(start, 1422)
      blocks.append(TimeBlock(event: o, top: top, bottom: max(top + 18, end)))
    }
    blocks.sort { ($0.top, $0.bottom, $0.id) < ($1.top, $1.bottom, $1.id) }
    var releases = [[Int]](repeating: [], count: 1441)
    var free = [Int]()
    var columnCount = 0, group = 0, cursor = 0
    for i in blocks.indices {
      while cursor <= blocks[i].top {
        free.append(contentsOf: releases[cursor])
        cursor += 1
      }
      if free.count == columnCount {
        for j in group..<i { blocks[j].width = columnCount }
        group = i
        columnCount = 0
        free.removeAll()
      }
      if let lane = free.popLast() { blocks[i].lane = lane }
      else { blocks[i].lane = columnCount; columnCount += 1 }
      releases[blocks[i].bottom].append(blocks[i].lane)
    }
    for j in group..<blocks.count { blocks[j].width = columnCount }
    return blocks
  }

  static func hourlyDraft(day: Date, hour: Int, in c: Calendar = Dates.local) -> Entry? {
    guard let start = c.date(bySettingHour: hour, minute: 0, second: 0, of: day),
      c.isDate(start, inSameDayAs: day), c.component(.hour, from: start) == hour else { return nil }
    var end = start.addingTimeInterval(3600)
    if c.component(.hour, from: end) == hour {
      end = c.nextDate(after: end, matching: DateComponents(minute: 0, second: 0),
        matchingPolicy: .nextTime) ?? end
    }
    return Entry(start: start, end: end, allDay: false,
      zone: c.timeZone.identifier)
  }
}

// Display-space dates. All-day end dates stay inclusive until the EventKit boundary.
struct CalendarShift {
  let event: Occurrence
  let days: Int
  let minutes: Int
  private(set) var start: Date
  private(set) var end: Date

  init?(_ event: Occurrence, from source: Date, to target: Date,
    minutes: Int = 0, edge: Edge? = nil, in c: Calendar = Dates.local
  ) {
    let days = Dates.days(source, target, in: c)
    guard days != 0 || minutes != 0 else { return nil }
    guard edge == nil || event.externalID == nil else { return nil }
    self.event = event
    self.days = days
    self.minutes = minutes
    if event.item.allDay {
      guard minutes == 0 else { return nil }
      start = edge == .end ? event.start : Dates.add(days, to: event.start, in: c)
      end = edge == .start ? event.end : Dates.add(days, to: event.end, in: c)
    } else {
      // Do arithmetic in civil time so a horizontal drag preserves the displayed
      // start hour across DST. Reject nonexistent wall times instead of normalizing.
      let utc = Dates.calendar(TimeZone(secondsFromGMT: 0)!)
      let fields: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
      // An end resize must not validate a hypothetical move of the start into a DST gap.
      let anchor = edge == .end ? event.end : event.start
      guard let wall = utc.date(from: c.dateComponents(fields, from: anchor)) else { return nil }
      let wanted = utc.dateComponents(fields, from: wall.addingTimeInterval(Double(days * 1440 + minutes) * 60))
      guard let date = c.date(from: wanted), c.dateComponents(fields, from: date) == wanted else { return nil }
      start = edge == .end ? event.start : date
      switch edge {
      case .start: end = event.end
      case .end: end = date
      case nil: end = date.addingTimeInterval(event.end.timeIntervalSince(event.start))
      }
    }
    if edge != nil && (event.item.allDay ? end < start : end <= start) { return nil }
  }

  enum Edge { case start, end }
  func resizing(_ edge: Edge, in c: Calendar = Dates.local) -> CalendarShift? {
    CalendarShift(event, from: event.start, to: Dates.add(days, to: event.start, in: c),
      minutes: minutes, edge: edge, in: c)
  }

  func localItem(in c: Calendar = Dates.local) -> Entry {
    var item = event.seriesStart == nil ? event.item : event.detached()
    if event.externalID != nil {
      item.id = UUID()
      item.zone = c.timeZone.identifier
      item.notes = ""
    }
    let zone = Dates.calendar(TimeZone(identifier: item.zone) ?? c.timeZone)
    item.start = item.allDay ? Dates.civil(start, from: c, to: zone) : start
    item.end = item.allDay ? Dates.civil(end, from: c, to: zone) : end
    return item
  }

  func externalDates(in zone: Calendar, view: Calendar = Dates.local) -> (Date, Date) {
    if !event.item.allDay { return (start, end) }
    return (Dates.civil(start, from: view, to: zone),
      Dates.add(1, to: Dates.civil(end, from: view, to: zone), in: zone))
  }

  func saveLocal(_ store: Store, in c: Calendar = Dates.local) -> UUID? {
    guard event.externalID == nil else { return nil }
    let item = localItem(in: c)
    let saved = event.seriesStart != nil ? store.changeOccurrence(event, to: item)
      : store.save(item, replacing: event.item)
    return saved ? item.id : nil
  }
}

extension Layout {
  static func rangeDraft(day: Date, from a: Int, to b: Int, in c: Calendar = Dates.local) -> Entry? {
    func instant(_ minute: Int) -> Date? {
      if minute == 1440 { return Dates.add(1, to: c.startOfDay(for: day), in: c) }
      var parts = c.dateComponents([.year, .month, .day], from: day)
      parts.hour = minute / 60
      parts.minute = minute % 60
      guard let date = c.date(from: parts), c.component(.hour, from: date) == parts.hour,
        c.component(.minute, from: date) == parts.minute else { return nil }
      return date
    }
    guard a >= 0, a < b, b <= 1440, let start = instant(a), let end = instant(b),
      end > start else { return nil }
    return Entry(start: start, end: end, allDay: false, zone: c.timeZone.identifier)
  }
}

extension Occurrence {
  var selectable: Bool { externalID == nil && item.frequency == .none }

  static func translated(_ events: [Occurrence], days: Int, minutes: Int, copy: Bool,
    in c: Calendar = Dates.local) -> [Entry]? {
    var result = [Entry]()
    for event in events {
      let offset = event.item.allDay ? 0 : minutes
      var entry: Entry
      if days == 0 && offset == 0 {
        guard copy || event.selectable else { return nil }
        entry = event.seriesStart == nil ? event.item : event.detached()
        if event.externalID != nil {
          entry.notes = ""
          entry.zone = c.timeZone.identifier
          entry.start = event.start
          entry.end = event.end
        }
      } else {
        guard let move = CalendarShift(event, from: event.start,
          to: Dates.add(days, to: event.start, in: c), minutes: offset, in: c) else { return nil }
        entry = move.localItem(in: c)
      }
      guard copy || event.selectable else { return nil }
      result.append(copy ? entry.duplicate() : entry)
    }
    return result
  }
}
