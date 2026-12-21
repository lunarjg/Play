import Foundation

// Store calendar days at UTC midnight. Display the same dates in every time zone.
struct PlannerPeriod: Codable, Equatable {
  static let key = "plannerPeriod"
  private static let utc = Dates.calendar(TimeZone(secondsFromGMT: 0)!)
  var name: String
  var visible: Bool
  private var first: Date
  private var last: Date

  static let winter = PlannerPeriod(name: "겨울 방학", visible: true,
    first: Dates.day(2026, 12, 21, in: utc), last: Dates.day(2027, 2, 28, in: utc))

  static func read(_ data: Data, winterLoaded: Bool, today: Date = Date()) -> Self {
    if let saved = try? JSONDecoder().decode(Self.self, from: data),
      saved.first <= saved.last, saved.first >= Dates.day(1, 1, 1, in: utc),
      saved.last <= Dates.day(9999, 12, 31, in: utc) { return saved }
    if winterLoaded { return winter }
    let start = Dates.civil(today, from: Dates.local, to: utc)
    return Self(name: "내 기간", visible: false, first: start, last: Dates.add(29, to: start, in: utc))
  }

  var title: String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "내 기간" : trimmed
  }
  var start: Date {
    get { Dates.civil(first, from: Self.utc, to: Dates.local) }
    set {
      first = Dates.civil(newValue, from: Dates.local, to: Self.utc)
      last = max(first, last)
    }
  }
  var end: Date {
    get { Dates.civil(last, from: Self.utc, to: Dates.local) }
    set { last = max(first, Dates.civil(newValue, from: Dates.local, to: Self.utc)) }
  }
  var count: Int { Dates.days(first, last, in: Self.utc) + 1 }
  func progress(_ date: Date, in calendar: Calendar = Dates.local) -> (fraction: Double, label: String) {
    let day = Dates.civil(date, from: calendar, to: Self.utc)
    let elapsed = Dates.days(first, day, in: Self.utc)
    if elapsed < 0 { return (0, "시작 D−\(-elapsed)") }
    let remaining = count - elapsed
    if remaining <= 0 { return (1, "종료") }
    return (Double(elapsed) / Double(count), remaining == 1 ? "오늘까지" : "\(remaining)일 남음")
  }
}
