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
struct Achievement {
  let focus: Int, chapters: Int, milestones: Int, tasks: Int
  init(_ a: Archive) {
    focus = Int(a.logs.reduce(0) { $0 + $1.seconds } / 300)
    let books = a.projects.filter { $0.kind == .study && $0.tracksChapters != false }
    // Linked books use their locked catalog XP per chapter; unlinked books 25 XP per chapter.
    chapters = books.reduce(0) { $0 + $1.chapterXP }
    milestones = 50 * books.filter { $0.target > $0.baseline && $0.fraction >= 1 }.count
    tasks = 10 * a.entries.filter { $0.status == .completed }.count
  }
  var total: Int { focus + chapters + milestones + tasks }
  // Level 1 begins at 0, level 2 at 100 and level 3 at 250 XP.
  static func threshold(_ level: Int) -> Int {
    let n = level - 1
    return 100 * n + 25 * n * (n - 1)
  }
  var level: Int {
    let n = Int((sqrt(5625 + 100 * Double(total)) - 75) / 50)
    return n + 1
  }
  var within: Int { total - Self.threshold(level) }
  var needed: Int { Self.threshold(level + 1) - Self.threshold(level) }
}
