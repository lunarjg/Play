import Foundation

enum GoalMetric: String, Choice {
  case focus = "Focus time"
  case checklist = "Checklist"
}
struct Goal: Codable, Identifiable, Equatable {
  var id = UUID(), title = "", metric = GoalMetric.focus
  var start = Dates.local.startOfDay(for: Date()), due: Date?, projectID: UUID?
  var hours = 3.0, steps: Set<UUID> = []
  func progress(_ archive: Archive, now: Date = Date(), in c: Calendar = Dates.local) -> (
    current: Double, target: Double
  ) {
    switch metric {
    case .checklist:
      let finished = archive.entries.filter { steps.contains($0.id) && $0.status == .completed }
      return (Double(finished.count), Double(steps.count))
    case .focus:
      let from = c.startOfDay(for: start)
      let to = due.map { Dates.add(1, to: c.startOfDay(for: $0), in: c) } ?? .distantFuture
      let logged = archive.logs.filter {
        (projectID == nil || projectID == $0.projectID) && $0.date >= from && $0.date < to
      }.reduce(0) { $0 + $1.seconds }
      var active = 0.0
      if let clock = archive.clock, let since = clock.started,
        projectID == nil || clock.projectID == projectID
      {
        active = max(0, min(now, to).timeIntervalSince(max(since, from)))
      }
      return ((logged + active) / 3600, hours)
    }
  }
}
