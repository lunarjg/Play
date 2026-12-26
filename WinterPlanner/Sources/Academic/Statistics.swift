import Charts
import SwiftUI

struct StatisticsView: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject var store: Store
  @AppStorage(Dates.sundayKey) private var sundayFirst = false
  @LocalState private var date = Date()
  var body: some View {
    let a = store.data
    let summary = StudyProgress(a, now: Date())
    let c = Dates.displayCalendar(sundayFirst: sundayFirst)
    let week = Dates.week(date, in: c)
    let weekEnd = Dates.add(7, to: week)
    let inWeek = a.logs.filter { $0.date >= week && $0.date < weekEnd }
    let month = c.dateInterval(of: .month, for: date)!
    let done = a.entries.filter { $0.status == .completed }.count
    let eligible = a.entries.filter { ![Status.cancelled, .unscheduled].contains($0.status) }.count
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          sectionTitle("Statistics")
          Spacer()
          DatePicker("Period containing", selection: $date, displayedComponents: .date)
        }
        HStack(spacing: 24) {
          metric(
            "Day",
            seconds: a.logs.filter { c.isDate($0.date, inSameDayAs: date) }.map(\.seconds).reduce(
              0, +))
          metric("Week", seconds: inWeek.map(\.seconds).reduce(0, +))
          metric(
            "Month",
            seconds: a.logs.filter { $0.date >= month.start && $0.date < month.end }.map(\.seconds)
              .reduce(0, +))
          Spacer()
          VStack(alignment: .trailing) {
            Text("Completed events · all time").foregroundStyle(.secondary)
            Text(
              eligible == 0
                ? "—" : "\(done) / \(eligible) · \(Int(100*Double(done)/Double(eligible)))%"
            ).font(.title2)
          }
        }
        weeklyChart(week, logs: inWeek)
        WeeklyPlanView(plan: WeeklyPlan(a, week: week, in: c))
        FocusHeatmap(date: date, week: week, summary: summary)
        Text("Project hours · selected week").font(.headline)
        ForEach(a.projects) { p in
          let weekly = p.weeklyFrom.map { $0 >= weekEnd ? 0 : p.weekly } ?? p.weekly
          let hours = inWeek.filter { $0.projectID == p.id }.map(\.seconds).reduce(0, +) / 3600
          HStack {
            Text(p.title).frame(width: 220, alignment: .leading)
            if weekly > 0 {
              ProgressView(value: min(hours, weekly), total: weekly).progressViewStyle(PlannerProgress())
              Text(
                "\(hours,format:.number.precision(.fractionLength(1))) / \(weekly,format:.number) h"
              ).monospacedDigit()
            } else {
              Spacer()
              Text(
                "\(hours,format:.number.precision(.fractionLength(1))) h logged · no target this week"
              ).foregroundStyle(.secondary)
            }
          }
        }
        Text("Time by category · selected week").font(.headline)
        let entries = Dictionary(uniqueKeysWithValues: a.entries.map { ($0.id, $0.category) })
        let projects = Dictionary(uniqueKeysWithValues: a.projects.map { ($0.id, $0.kind) })
        let groups = Dictionary(grouping: inWeek) { l in
          if let id = l.entryID, let cat = entries[id] { return cat.rawValue }
          if let id = l.projectID, let kind = projects[id] {
            return (kind == .study ? Category.study : Category.research).rawValue
          }
          return "General"
        }
        if groups.isEmpty { Text("No time recorded this week.").foregroundStyle(.secondary) }
        ForEach(groups.keys.sorted(), id: \.self) { k in
          HStack {
            Text(k)
            Spacer()
            Text(duration(groups[k, default: []].map(\.seconds).reduce(0, +)))
          }
        }
        Text("교재 진도 · 현재 완독 예상일").font(.headline)
        Text("예상 총 시간에서 기록 시간을 빼고 최근 14일의 하루 평균으로 계산합니다.").font(.caption).foregroundStyle(.secondary)
        ForEach(a.projects.filter { $0.kind == .study && ($0.tracksChapters != false || $0.estimate > 0) }) { p in
          HStack {
            Text(p.title)
            Spacer()
            if let forecast = summary.forecast(p) {
              Text(forecast, format: .dateTime.year().month().day()).foregroundStyle(accent)
            }
            if p.tracksChapters != false {
              Text(p.fraction, format: .percent.precision(.fractionLength(0)))
            }
          }
        }
      }.padding(22)
    }
  }
  private func weeklyChart(_ week: Date, logs inWeek: [WorkLog]) -> some View {
    let c = Dates.local
    let days = (0..<7).map { Dates.add($0, to: week) }
    return GroupBox("Study time this week") {
      Chart(days, id: \.self) { day in
        BarMark(
          x: .value("Day", day, unit: .day),
          y: .value(
            "Hours",
            inWeek.filter { c.isDate($0.date, inSameDayAs: day) }.map(\.seconds).reduce(0, +)
              / 3600)
        ).foregroundStyle(accent)
      }.chartXAxis {
        AxisMarks(values: .stride(by: .day)) {
          AxisValueLabel(format: .dateTime.weekday(.abbreviated))
        }
      }.frame(height: 155).padding(8).plannerArrival(week, style: .horizontal)
    }
  }
  func metric(_ title: String, seconds: Double) -> some View {
    VStack(alignment: .leading) {
      Text(title).foregroundStyle(.secondary)
      Text(duration(seconds)).font(.title2).monospacedDigit().rollingNumber(seconds)
    }
  }
}
