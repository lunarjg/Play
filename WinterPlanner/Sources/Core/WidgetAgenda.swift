import Foundation

// A short, read-only projection. Never serialize Entry, project data, notes or external calendars.
struct WidgetAgenda: Codable, Equatable {
  struct Row: Codable, Equatable, Identifiable {
    let id: UUID
    let title: String
    let time: Date?
  }
  let day: Date
  let events: [Row]
  let tasks: [Row]

  // The app publishes only today and tomorrow. Never load an unbounded or invalid snapshot.
  static func read(_ url: URL?) -> [Self] {
    guard let url, let handle = try? FileHandle(forReadingFrom: url) else { return [] }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: 65537), data.count <= 65536,
      let days = try? JSONDecoder().decode([Self].self, from: data), days.count <= 2,
      days.allSatisfy({ day in
        let rows = day.events + day.tasks
        return day.events.count <= 4 && day.tasks.count <= 4
          && Set(rows.map(\.id)).count == rows.count
          && rows.allSatisfy { $0.title.count <= 80 }
      }) else { return [] }
    return days
  }

  #if os(macOS)
  static var file: URL? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "PlannerGroup") as? String,
      !group.isEmpty else { return nil }
    return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
      .appendingPathComponent("widget-agenda.json")
  }
  #endif
}

// A separate, bounded calendar projection. No notes, URLs or external calendar records.
struct WidgetMonth: Codable, Equatable {
  struct Item: Codable, Equatable {
    let title: String
    let task: Bool
  }
  struct Day: Codable, Equatable {
    let count: Int
    let items: [Item]
  }
  let year: Int
  let month: Int
  let days: [Int: Day]

  static func read(_ url: URL?) -> [Self] {
    guard let url, let handle = try? FileHandle(forReadingFrom: url) else { return [] }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: 131073), data.count <= 131072,
      let months = try? JSONDecoder().decode([Self].self, from: data), months.count <= 2,
      months.allSatisfy({ page in
        (1...12).contains(page.month) && page.days.count <= 31 && page.days.allSatisfy { key, day in
          (1...31).contains(key) && day.items.count <= 3 && day.count >= day.items.count
            && day.items.allSatisfy { $0.title.utf8.count <= 96 }
        }
      }) else { return [] }
    return months
  }

  static func linkDate(_ value: String, zone: TimeZone = .current) -> Date? {
    let parts = value.split(separator: "-", omittingEmptySubsequences: false)
    guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
      (1900...2200).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = zone
    guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)),
      cal.component(.day, from: date) == d else { return nil }
    return date
  }

  #if os(macOS)
  static var file: URL? {
    WidgetAgenda.file?.deletingLastPathComponent().appendingPathComponent("widget-months.json")
  }
  #endif
}
