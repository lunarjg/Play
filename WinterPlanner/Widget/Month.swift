import Foundation

struct PlannerMonth {
  let year: Int
  let month: Int
  let today: Int
  let weekday: Int
  let cells: [Int]
  let startOfDay: Date
  let nextDay: Date

  init(_ date: Date, zone: TimeZone = .current) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    year = calendar.component(.year, from: date)
    month = calendar.component(.month, from: date)
    today = calendar.component(.day, from: date)
    weekday = calendar.component(.weekday, from: date) - 1
    let first = calendar.dateInterval(of: .month, for: date)!.start
    let offset = calendar.component(.weekday, from: first) - 1
    let days = calendar.range(of: .day, in: .month, for: date)!.count
    cells = (0..<42).map { index in
      let day = index - offset + 1
      return (1...days).contains(day) ? day : 0
    }
    startOfDay = calendar.startOfDay(for: date)
    nextDay = calendar.dateInterval(of: .day, for: date)!.end
  }
}
