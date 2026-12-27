import Foundation

protocol Choice: RawRepresentable, CaseIterable, Identifiable, Codable where RawValue == String {}
extension Choice { var id: String { rawValue } }

enum Category: String, Choice {
  case coursework = "Coursework"
  case group = "Study Group"
  case study = "Self Study"
  case research = "Research"
  case academic = "Academic Event"
  case deadline = "Deadline"
  case travel = "Travel"
  case personal = "Personal"
  case rest = "Rest"
  var hex: String {
    switch self {
    case .coursework: return "4879D1"
    case .group: return "9169BC"
    case .study: return "44885F"
    case .research: return "288C89"
    case .academic: return "C77D32"
    case .deadline: return "C85C59"
    case .travel: return "B59226"
    case .personal: return "C46B92"
    case .rest: return "75818A"
    }
  }
}
enum Status: String, Choice {
  case confirmed = "Confirmed"
  case tentative = "Tentative"
  case unscheduled = "Unscheduled"
  case completed = "Completed"
  case cancelled = "Cancelled"
}
enum Frequency: String, Choice {
  case none = "None"
  case daily = "Daily"
  case weekly = "Weekly"
  case monthly = "Monthly"
  case yearly = "Yearly"
}
enum Priority: String, Choice {
  case normal = "Normal"
  case high = "High"
  case low = "Low"
}
struct Entry: Codable, Identifiable, Equatable {
  var id = UUID(), title = "", notes = ""
  // All-day ends are inclusive. Timed ends are exclusive. Unscheduled entries have neither date.
  var start: Date?, end: Date?, allDay = true, zone = TimeZone.current.identifier
  var category = Category.personal, color: String?, status = Status.confirmed,
    priority = Priority.normal
  var beforeCompletion: Status?
  // Older archives omit this flag. An event alert alone does not make an event a task.
  var isTask: Bool?
  var countdown: Bool?

  mutating func setTaskCompleted(_ completed: Bool) {
    guard isTask == true, status != .cancelled, completed != (status == .completed) else { return }
    if completed {
      beforeCompletion = status
      status = .completed
    } else {
      status = start == nil ? .unscheduled : (beforeCompletion == .tentative ? .tentative : .confirmed)
      beforeCompletion = nil
    }
  }
  var excludedDays: Set<Date>? // Midnight in the series time zone.
  var frequency = Frequency.none, repeatUntil: Date?, reminder: Int?, projectID: UUID?,
    estimate = 0.0
}
enum ProjectKind: String, Choice {
  case study = "Study"
  case research = "Research"
}
struct Project: Codable, Identifiable, Equatable {
  var id = UUID(), title = "", kind = ProjectKind.study, goal = "", notes = ""
  var chapters = 1, baseline = 0, target = 1, done: Set<Int> = []
  var weeklyFrom: Date?, tracksChapters: Bool?, due: Date?, estimate = 0.0, weekly = 0.0
  var progress = "", weeklyGoal = "", questions = "", ideas = "", stage = "Exploring",
    paper = "Not started"
  // Optional catalog link (absent in planners saved before 1.2).
  var dailyMinutes: Int?
  var mobileNotesID: UUID?
  var book: BookLink?
  var currentChapter: Int {
    (1...max(1, chapters)).first(where: { !done.contains($0) }) ?? chapters
  }
  var fraction: Double {
    guard target > baseline else { return 1 }
    return Double(done.filter { $0 > baseline && $0 <= target }.count) / Double(target - baseline)
  }
}
struct StudyBook: Codable, Equatable {
  let id: String, title: String
  init(_ book: BookLink) { id = book.id; title = book.title }
}

struct WorkLog: Codable, Identifiable, Equatable {
  var id = UUID(), date = Date(), seconds = 0.0, projectID: UUID?, entryID: UUID?
  var studyBook: StudyBook?
}
struct ClockState: Codable, Equatable {
  var focusMinutes: Int?
  var restUntil: Date?
  var projectID: UUID?, entryID: UUID?, started: Date?, elapsed: Double?
  var studyBook: StudyBook?
}
extension Archive {
  // Log rows from before book tracking are project records. Never reassign a
  // previous book's tagged sessions to a replacement book on the same project.
  func studyToday(at now: Date, in c: Calendar = Dates.local) -> [UUID: Double] {
    let projectsByID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
    var result = [UUID: Double]()
    for log in logs where c.isDate(log.date, inSameDayAs: now) {
      guard let id = log.projectID, let project = projectsByID[id], project.kind == .study,
        log.studyBook?.id == project.book?.id else { continue }
      result[id, default: 0] += log.seconds
    }
    return result
  }
}

struct DeletedEntry: Codable, Identifiable, Equatable {
  var id: UUID { item.id }
  let item: Entry
  let deleted: Date
  let goalIDs: Set<UUID>
  let logIDs: Set<UUID>
  var mobileDeletionID: UUID?
}

extension Entry {
  func duplicate() -> Entry {
    var copy = self
    copy.id = UUID()
    copy.excludedDays = nil
    copy.title = String(title.prefix(494)) + " (복사)"
    if status == .completed || status == .cancelled {
      copy.status = start == nil ? .unscheduled : .confirmed
    }
    copy.beforeCompletion = nil
    return copy
  }

  func matches(_ query: String) -> Bool {
    LibraryQuery(query).matches(self)
  }
}

enum LibraryScope: String, CaseIterable {
  case all = "전체", events = "내 일정", tasks = "할 일", external = "외부", hidden = "숨김"

  func includesLocal(_ item: Entry, hidden: Bool) -> Bool {
    switch self {
    case .all: return true
    case .events: return item.isTask != true
    case .tasks: return item.isTask == true
    case .external: return false
    case .hidden: return hidden
    }
  }
}

struct LibraryQuery {
  private let terms: [String]

  init(_ text: String) {
    terms = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
  }

  func matches(_ item: Entry, source: String = "") -> Bool {
    matches(title: item.title, notes: item.notes, source: source)
  }

  func matches(title: String, notes: String = "", source: String = "") -> Bool {
    terms.allSatisfy { term in
      title.localizedStandardContains(term) || notes.localizedStandardContains(term)
        || source.localizedStandardContains(term)
    }
  }
}

struct Archive: Codable, Equatable {
  var trash: [DeletedEntry]?
  var phone: PhoneHistory?
  var goals: [Goal]? = []
  var version = 3, entries: [Entry] = [], projects: [Project] = [], logs: [WorkLog] = []
  var clock: ClockState?, winterLoaded = false, palette: [String: String]? = [:]
}
struct PlannerError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}
