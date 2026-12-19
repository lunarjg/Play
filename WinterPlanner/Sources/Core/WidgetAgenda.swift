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

  #if os(macOS)
  static var file: URL? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "PlannerGroup") as? String,
      !group.isEmpty else { return nil }
    return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
      .appendingPathComponent("widget-agenda.json")
  }
  #endif
}
