import Foundation

enum Winter {
  static let cal = Dates.calendar(TimeZone(identifier: "Asia/Seoul")!)
  static func date(_ m: Int, _ d: Int) -> Date { Dates.day(m == 12 ? 2026 : 2027, m, d, in: cal) }
  static func load(_ a: inout Archive) {
    guard !a.winterLoaded else { return }
    a.winterLoaded = true
    func project(_ name: String, _ hours: Double, _ kind: ProjectKind = .study) -> Project {
      var p = Project()
      p.title = name
      p.weekly = hours
      p.kind = kind
      p.weeklyFrom = date(1, 11)
      return p
    }
    let groupNote =
      "Together, the two groups plan 2–3 meetings per week. Weekdays, times and duration are open."
    var topology = project("Topology and Geometry", 6)
    var algebra = project("Hoffman & Kunze — Linear Algebra", 6)
    topology.notes = groupNote
    algebra.notes = groupNote
    topology.tracksChapters = false
    algebra.tracksChapters = false
    var cc = project("Characteristic Classes", 8)
    cc.chapters = 21
    cc.baseline = 6
    cc.target = 11
    cc.done = Set(1...6)
    cc.estimate = 60
    cc.due = date(2, 28)
    cc.goal = "Study Chapters 7–11. Chapter 12 onward is optional."
    cc.notes =
      "J. W. Milnor and J. D. Stasheff. Cohomology studied through the Universal Coefficient Theorem. Prioritize the report through December 31. Begin sustained reading in January."
    var j = project("Jones Polynomial", 6, .research)
    j.goal =
      "Organize evaluations of the Jones polynomial at roots of unity and draft a paper. Submission is a possible winter goal."
    var k = project("Positive Knots and Turaev Genus", 8, .research)
    k.goal = "Open problem: prove that g_T(K) < g(K) for every nontrivial positive knot K."
    k.ideas =
      "Alternating decomposition graphs; private vertices; A-private and B-private vertices; Seifert and Turaev genus; combinatorial and low-dimensional topology."
    a.projects += [topology, algebra, cc, j, k]
    func event(
      _ title: String, _ cat: Category, _ start: Date? = nil, _ end: Date? = nil,
      _ state: Status = .confirmed, _ notes: String = "", _ p: UUID? = nil,
      _ priority: Priority = .normal
    ) {
      var e = Entry()
      e.title = title
      e.category = cat
      e.start = start
      e.end = end ?? start
      e.zone = "Asia/Seoul"
      e.status = start == nil ? .unscheduled : state
      e.notes = notes
      e.projectID = p
      e.priority = priority
      a.entries.append(e)
    }
    event("Winter Break", .rest, date(12, 21), date(2, 28))
    event(
      "Creative Writing · 계절학기", .coursework, date(12, 21), date(1, 10), .confirmed,
      "Three-week course period. Class meetings and holidays are unknown.")
    event(
      "명품스터디 클럽 결과보고서 제출", .deadline, date(12, 31), nil, .confirmed,
      "Highest priority in December.", nil, .high)
    event(
      "결과보고서 초안 완성", .deadline, date(12, 29), nil, .tentative, "Suggested finish date.", nil, .high)
    event("MCUS 2027", .academic, date(1, 14), date(1, 16))
    event("MIMIC Homecoming", .academic, date(1, 30), nil, .tentative)
    event(
      "MCUS Lightning Talk & preparation", .academic, nil, nil, .unscheduled,
      "Participation undecided. Candidate: Adams theorem and vector fields on spheres.")
    event(
      "Overseas trip · 3 nights, 4 days", .travel, nil, nil, .unscheduled,
      "Early February is only a candidate.")
    for p in [topology, algebra] { event(p.title, .group, nil, nil, .unscheduled, groupNote, p.id) }
    for (title, m, d, n, f) in [
      ("Chapter 7", 1, 1, 1, 10), ("MCUS first · optional reading", 1, 11, 1, 17),
      ("Chapter 8", 1, 18, 1, 24), ("Chapter 9", 1, 25, 1, 31), ("Chapter 10", 2, 1, 2, 7),
      ("Chapter 11", 2, 8, 2, 21), ("Review & catch up", 2, 22, 2, 28),
    ] {
      event(
        "CC · " + title, .study, date(m, d), date(n, f), .tentative, "Editable reading target.",
        cc.id)
    }
  }
}
