import SwiftUI

struct FocusGoal: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject private var store: Store
  @AppStorage("focusDailyMinutes") private var minutes = 120
  @LocalState private var editing = false

  var body: some View {
    TimelineView(.everyMinute) { tick in
      let day = Dates.local.startOfDay(for: tick.date)
      let end = Dates.add(1, to: day)
      let saved = store.data.logs.reduce(0.0) { $0 + ($1.date >= day && $1.date < end ? $1.seconds : 0) }
      TimelineView(.periodic(from: .now, by: store.data.clock?.started == nil ? 60 : 1)) { update in
        let total = saved + (store.data.clock?.live(from: day, to: min(end, update.date)) ?? 0)
        let ratio = min(1, total / (Double(max(1, minutes)) * 60))
        Button { editing.toggle() } label: {
          HStack(spacing: 8) {
            ZStack {
              Circle().stroke(accent.opacity(0.16), lineWidth: 4)
              Circle().trim(from: 0, to: ratio).stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
              if ratio >= 1 { Image(systemName: "checkmark").foregroundStyle(accent) }
            }.frame(width: 29, height: 29)
            VStack(alignment: .leading, spacing: 2) {
              Text("오늘 집중 · \(Int(ratio * 100))%").font(.caption.bold())
              Text("\(Int(total / 60)) / \(minutes)분").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("하루 전체 집중 목표 변경")
      }
    }.popover(isPresented: $editing) {
      VStack(alignment: .leading) {
        Text("하루 전체 집중 목표").font(.headline)
        Stepper("\(minutes)분", value: $minutes, in: 5...1440, step: 5)
        HStack {
          ForEach([30, 60, 120, 240], id: \.self) { n in
            Button("\(n)분") { minutes = n }
          }
        }
        Text("교재·연구·자유 집중과 수동 기록을 모두 합산합니다.").font(.caption)
      }.padding()
    }
  }
}

struct FocusHeatmap: View {
  @Environment(\.plannerAccent) private var accent
  let date: Date
  let summary: StudyProgress
  private let labels = ["월", "화", "수", "목", "금", "토", "일"]

  var body: some View {
    let start = Dates.add(-77, to: Dates.week(date))
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Text("집중 기록 · 선택 주까지 12주").font(.headline)
        Spacer()
        Text("저장된 시간 · 진할수록 오래 집중").foregroundStyle(.secondary).font(.caption)
      }
      ForEach(0..<7, id: \.self) { weekday in
        HStack(spacing: 6) {
          Text(labels[weekday]).font(.caption).foregroundStyle(.secondary)
          ForEach(0..<12, id: \.self) { week in
            cell(Dates.add(week * 7 + weekday, to: start))
          }
        }
      }
    }.padding(14).background(accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
  }

  private func cell(_ day: Date) -> some View {
    let value = summary.saved[day, default: 0]
    let label = day.formatted(date: .abbreviated, time: .omitted) + " · " + stopwatch(value)
    return RoundedRectangle(cornerRadius: 4)
      .fill(value == 0 ? Color.secondary.opacity(0.11) : accent.opacity(0.24 + min(0.76, value / 14400)))
      .frame(height: 16)
      .overlay {
        if Dates.local.isDate(day, inSameDayAs: date) {
          RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary, lineWidth: 1.5)
        }
      }
      .help(label).accessibilityElement().accessibilityLabel(label)
  }
}

struct WeeklyPlanView: View {
  let plan: WeeklyPlan

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("일정 계획과 실제 집중 · 선택 주").font(.headline)
      if plan.planned > 0 {
        HStack {
          Text("예상 \(duration(plan.planned)) · 기록 \(duration(plan.recorded))")
          Spacer()
          Text(duration(abs(plan.planned - plan.recorded)) + (plan.recorded > plan.planned ? " 초과" : " 남음"))
        }.monospacedDigit()
        ProgressView(value: min(1, plan.recorded / plan.planned)).progressViewStyle(PlannerProgress())
        Text("이번 주에 시작하는 일정 \(plan.occurrences)건의 예상 시간과 해당 일정에 연결된 주간 기록입니다.")
          .foregroundStyle(.secondary).font(.caption)
      } else {
        Text("일정에 예상 시간을 입력한 뒤 Focus에서 그 일정을 선택해 공부하세요.")
          .foregroundStyle(.secondary)
      }
    }
  }
}
