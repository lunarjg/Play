import Foundation

struct PlannerMonth {
  let year: Int
  let month: Int
  let today: Int
  let weekday: Int  // Index into the Sunday-first widget header (0...6).
  let cells: [Int]
  let startOfDay: Date
  let nextDay: Date

  init(_ date: Date, zone: TimeZone = .current) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let day = calendar.component(.day, from: date)
    year = calendar.component(.year, from: date)
    month = calendar.component(.month, from: date)
    today = day
    // Sunday-first grid, including months that span six weeks.
    let calendarWeekday = calendar.component(.weekday, from: date)
    weekday = calendarWeekday - 1
    let offset = ((calendarWeekday - day) % 7 + 7) % 7
    let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 0
    cells = (0..<42).map { index in
      let number = index - offset + 1
      return number > 0 && number <= count ? number : 0
    }
    startOfDay = calendar.startOfDay(for: date)
    let end = calendar.dateInterval(of: .day, for: date)?.end
    nextDay = end.flatMap { $0 > date ? $0 : nil } ?? date.addingTimeInterval(3600)
  }
}
