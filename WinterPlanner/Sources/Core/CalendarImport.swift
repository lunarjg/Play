import Foundation

// Snapshot only. Never store EventKit identifiers, attendees, alarms or URLs.
struct CalendarImport {
  var rows: [Entry] = []
  var skipped = 0

  init() {}

  init(events: [Occurrence], from start: Date, to end: Date) {
    for event in events where event.externalID != nil && event.start < end
      && event.lastDay(in: Dates.local) >= start {
      var row = event.item
      row.id = UUID()
      row.start = event.start
      row.end = event.end
      if row.allDay { row.zone = Dates.local.timeZone.identifier }
      row.frequency = .none
      row.repeatUntil = nil
      row.excludedDays = nil
      row.reminder = nil
      if row.status == .cancelled || (!row.allDay && event.end <= event.start) {
        skipped += 1
      } else { rows.append(row) }
    }
  }

  private struct Key: Hashable {
    let title: String
    let start: Date?
    let end: Date?
    let allDay: Bool
    init(_ entry: Entry) {
      title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
      allDay = entry.allDay
      let zone = Dates.calendar(TimeZone(identifier: entry.zone) ?? .current)
      start = entry.start.map { entry.allDay ? Dates.civil($0, from: zone, to: Dates.local) : $0 }
      end = entry.end.map { entry.allDay ? Dates.civil($0, from: zone, to: Dates.local) : $0 }
    }
  }

  func unique(excluding existing: [Entry]) -> [Entry] {
    var seen = Set(existing.map(Key.init))
    return rows.filter { seen.insert(Key($0)).inserted }
  }

  // Strict, single-event subset of RFC 5545. Unsupported recurrences must not
  // silently turn into a single meeting. EventKit can expand them instead.
  init(ics data: Data) throws {
    guard data.count <= Files.limit, let text = String(data: data, encoding: .utf8) else {
      throw PlannerError("12MB 이하 UTF-8 캘린더 파일을 선택하세요.")
    }
    let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")
      .split(separator: "\n")
    var fields = [String: (String, String)]()
    var inside = false, alarm = false, unsupported = false, cancellation = false
    for line in lines {
      // Parameter strings may contain colons, e.g. ALTREP="https://…".
      var quoted = false
      guard let split = line.firstIndex(where: {
        if $0 == "\"" { quoted.toggle() }
        return !quoted && $0 == ":"
      }) else { continue }
      let header = String(line[..<split])
      let name = String(header.prefix { $0 != ";" }).uppercased()
      let value = String(line[line.index(after: split)...])
      if !inside, name == "BEGIN", value.uppercased() == "VCALENDAR" {
        cancellation = false
      } else if !inside, name == "METHOD", value.uppercased() == "CANCEL" {
        cancellation = true
      } else if name == "BEGIN", value.uppercased() == "VEVENT" {
        inside = true; alarm = false; unsupported = false; fields = [:]
      } else if inside {
        if name == "END", value.uppercased() == "VEVENT" {
          inside = false
          if !unsupported, !cancellation, !alarm, let row = Self.parse(fields) { rows.append(row) }
          else { skipped += 1 }
        } else if name == "BEGIN" { alarm = true }
        else if name == "END" { alarm = false }
        else if !alarm {
          if ["RRULE","RDATE","EXDATE","RECURRENCE-ID","DURATION","EXRULE"].contains(name)
            || header.uppercased().contains("ENCODING=") { unsupported = true }
          if ["SUMMARY","DTSTART","DTEND","DESCRIPTION","STATUS"].contains(name) {
            if fields[name] != nil { unsupported = true }
            fields[name] = (header, value)
          }
        }
      }
    }
    if inside { skipped += 1 }
    if rows.isEmpty && skipped == 0 { throw PlannerError("파일에서 VEVENT 일정을 찾지 못했습니다.") }
  }

  private static func unescape(_ text: String) -> String {
    var result = "", escaped = false
    for ch in text {
      if escaped { result.append(ch == "n" || ch == "N" ? "\n" : ch); escaped = false }
      else if ch == "\\" { escaped = true }
      else { result.append(ch) }
    }
    return result
  }

  private static func parse(_ fields: [String: (String,String)]) -> Entry? {
    guard fields["STATUS"]?.1.uppercased() != "CANCELLED",
      let raw = fields["DTSTART"], let (a, zone, allDay) = instant(raw) else { return nil }
    var b = a
    if let end = fields["DTEND"] {
      guard let (date, _, sameType) = instant(end), sameType == allDay, date > a else { return nil }
      b = allDay ? Dates.add(-1, to: date, in: zone) : date
    } else if !allDay { return nil }
    let title = unescape(fields["SUMMARY"]?.1 ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let notes = unescape(fields["DESCRIPTION"]?.1 ?? "")
    guard title.count <= 500, notes.count <= 100000,
      a.timeIntervalSinceReferenceDate >= -4_000_000_000, b.timeIntervalSinceReferenceDate <= 7_000_000_000,
      b.timeIntervalSince(a) <= 3660 * 86400 else { return nil }
    return Entry(title: title.isEmpty ? "제목 없음" : title, notes: notes, start: a, end: b,
      allDay: allDay, zone: zone.timeZone.identifier,
      status: fields["STATUS"]?.1.uppercased() == "TENTATIVE" ? .tentative : .confirmed)
  }

  private static func instant(_ field: (String,String)) -> (Date, Calendar, Bool)? {
    let (header, raw) = field
    let utc = raw.hasSuffix("Z")
    let value = utc ? String(raw.dropLast()) : raw
    let allDay = value.count == 8
    guard allDay || (value.count == 15 && value.dropFirst(8).first == "T") else { return nil }
    let params = header.split(separator: ";").dropFirst()
    let zones = params.filter { $0.uppercased().hasPrefix("TZID=") }
    let types = params.filter { $0.uppercased().hasPrefix("VALUE=") }
    guard zones.count <= 1, types.count <= 1,
      types.allSatisfy({ $0.uppercased() == (allDay ? "VALUE=DATE" : "VALUE=DATE-TIME") }),
      !(utc && (allDay || !zones.isEmpty)), !(allDay && !zones.isEmpty)
    else { return nil }
    var c = Dates.local
    if utc { c = Dates.calendar(TimeZone(secondsFromGMT: 0)!) }
    else if let parameter = zones.first {
      let id = String(parameter.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
      guard let zone = TimeZone(identifier: id) else { return nil }
      c = Dates.calendar(zone)
    }
    let digits = value.filter { $0 != "T" }
    guard digits.count == (allDay ? 8 : 14), digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
    func num(_ offset: Int, _ length: Int = 2) -> Int? { Int(digits.dropFirst(offset).prefix(length)) }
    let parts = DateComponents(year: num(0,4), month: num(4), day: num(6),
      hour: num(8) ?? 0, minute: num(10) ?? 0, second: num(12) ?? 0)
    guard let date = c.date(from: parts),
      c.dateComponents([.year,.month,.day,.hour,.minute,.second], from: date) == parts else { return nil }
    return (date, c, allDay)
  }
}
