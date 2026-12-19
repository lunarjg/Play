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
