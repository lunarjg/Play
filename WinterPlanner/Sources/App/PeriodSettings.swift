import SwiftUI

struct PeriodSettings: View {
  @EnvironmentObject var store: Store
  @AppStorage(PlannerPeriod.key) private var raw = Data()

  private var period: Binding<PlannerPeriod> {
    Binding(get: { PlannerPeriod.read(raw, winterLoaded: store.data.winterLoaded) },
      set: { if let data = try? JSONEncoder().encode($0) { raw = data } })
  }

  var body: some View {
    let value = period.wrappedValue
    Section("플래너 왼쪽 아래") {
      Toggle("기간 표시", isOn: period.visible)
      TextField("이름", text: period.name, prompt: Text("예: 여름 방학, 1학기"))
      DatePicker("시작일", selection: period.start, displayedComponents: .date)
      DatePicker("종료일", selection: period.end, in: value.start..., displayedComponents: .date)
      Text("종료일 포함 \(value.count)일 · \(value.progress(Date()).label)").font(.caption)
      Button("겨울 방학 기본값 사용") { period.wrappedValue = .winter }
      Text("이 Mac에 자동 저장됩니다. 기간을 바꿔도 일정과 할 일은 그대로 유지됩니다.").font(.caption)
    }
  }
}

struct PeriodFooter: View {
  @EnvironmentObject var nav: Navigation
  @EnvironmentObject var store: Store
  @AppStorage(PlannerPeriod.key) private var raw = Data()

  var body: some View {
    let value = PlannerPeriod.read(raw, winterLoaded: store.data.winterLoaded)
    if value.visible {
      TimelineView(.everyMinute) { time in
        let progress = value.progress(time.date)
        Button(action: nav.openPeriodSettings) {
          HStack {
            Text(value.title).lineLimit(1).frame(maxWidth: 100, alignment: .leading)
            ProgressView(value: progress.fraction).progressViewStyle(PlannerProgress()).frame(width: 72)
            Text(progress.label).lineLimit(1)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
          .help("\(value.title) · \(value.start.formatted(date: .numeric, time: .omitted)) – \(value.end.formatted(date: .numeric, time: .omitted)) · 기간 설정")
      }
    } else if raw.isEmpty {
      Button("기간 설정", action: nav.openPeriodSettings)
    }
  }
}
