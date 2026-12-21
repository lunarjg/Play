import Foundation

extension ClockState {
  var deadline: Date? {
    guard let started, let focusMinutes else { return nil }
    return started.addingTimeInterval(max(0, Double(focusMinutes) * 60 - (elapsed ?? 0)))
  }

  func cutoff(_ now: Date) -> Date { min(now, deadline ?? now) }

  func live(from: Date, to: Date) -> Double {
    guard let started else { return 0 }
    return max(0, cutoff(to).timeIntervalSince(max(started, from)))
  }

  func displaySeconds(_ now: Date) -> Double {
    if let restUntil { return max(0, ceil(restUntil.timeIntervalSince(now))) }
    let total = (elapsed ?? 0) + live(from: .distantPast, to: now)
    if let focusMinutes { return max(0, ceil(Double(focusMinutes) * 60 - total)) }
    return total
  }

  func phase(_ now: Date) -> String {
    if let restUntil { return now < restUntil ? "휴식 중" : "휴식 완료" }
    return started == nil ? "일시정지" : "집중 중"
  }
}

struct StudyProgress {
  var saved: [Date: Double] = [:]
  private var recent: [UUID: Double] = [:]
  private var total: [UUID: Double] = [:]
  private let today: Date
  private let calendar: Calendar

  init(_ archive: Archive, now: Date, in c: Calendar = Dates.local) {
    calendar = c
    today = c.startOfDay(for: now)
    let start = Dates.add(-13, to: today, in: c)
    let projects = Dictionary(uniqueKeysWithValues: archive.projects.map { ($0.id, $0) })
    for log in archive.logs {
      let date = c.startOfDay(for: log.date)
      saved[date, default: 0] += log.seconds
      guard log.date <= now, let id = log.projectID, let project = projects[id], project.kind == .study,
        project.book?.id == log.studyBook?.id else { continue }
      total[id, default: 0] += log.seconds
      if date >= start { recent[id, default: 0] += log.seconds }
    }
  }

  // Estimate only from saved time tagged to this book, including inactive days.
  func forecast(_ project: Project) -> Date? {
    guard project.estimate > 0, let seconds = recent[project.id], seconds > 0,
      project.tracksChapters == false || project.done.count < project.chapters else { return nil }
    let remaining = project.estimate * 3600 - total[project.id, default: 0]
    let days = ceil(remaining * 14 / seconds)
    guard days > 0 && days <= 3650 else { return nil }
    return Dates.add(Int(days), to: today, in: calendar)
  }
}

struct WeeklyPlan {
  var planned = 0.0
  var recorded = 0.0
  var occurrences = 0

  init(_ data: Archive, week: Date, in c: Calendar = Dates.local) {
    let from = Dates.week(week, in: c)
    let to = Dates.add(7, to: from, in: c)
    var ids = Set<UUID>()
    for entry in data.entries where entry.estimate > 0 && entry.status != .cancelled {
      let count = Layout.occurrences(entry, from: from, to: to, in: c).filter { $0.start >= from }.count
      guard count > 0 else { continue }
      occurrences += count
      planned += Double(count) * entry.estimate * 3600
      ids.insert(entry.id)
    }
    for log in data.logs where log.date >= from && log.date < to {
      if let id = log.entryID, ids.contains(id) { recorded += log.seconds }
    }
  }
}
