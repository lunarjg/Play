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
