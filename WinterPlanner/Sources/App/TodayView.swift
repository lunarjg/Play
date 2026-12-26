import SwiftUI

struct TodayView: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject private var apple: AppleCalendar
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var nav: Navigation

  var body: some View {
    TimelineView(.everyMinute) { tick in
      let day = Dates.local.startOfDay(for: tick.date)
      let next = Dates.add(1, to: day)
      let events = apple.visible(store.data.entries).filter { $0.isTask != true }.flatMap {
        Layout.occurrences($0, from: day, to: next)
      } + apple.events.filter { $0.start < next && $0.lastDay(in: Dates.local) >= day }
      let sorted = events.filter { $0.item.status != .cancelled }.sorted {
        if $0.item.allDay != $1.item.allDay { return $0.item.allDay }
        return ($0.start, $0.item.title) < ($1.start, $1.item.title)
      }
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .firstTextBaseline) {
          sectionTitle("오늘")
          Text(day.formatted(.dateTime.month().day().weekday(.wide)))
            .font(.title3).foregroundStyle(.secondary)
          Spacer()
          Button("달력에서 보기") {
            nav.date = day
            nav.page = .calendar
          }
        }
        CountdownStrip(day: day)
        HStack(alignment: .top, spacing: 20) {
          VStack(alignment: .leading, spacing: 8) {
            Text("일정 · \(sorted.count)").font(.headline).rollingNumber(Double(sorted.count))
            if sorted.isEmpty {
              ContentUnavailableView {
                Label("오늘 일정이 없습니다", systemImage: "calendar")
              } description: {
                Text("새 일정을 추가해 하루를 계획하세요.")
              } actions: {
                Button("일정 추가") { nav.new(day) }.plannerPrimary()
              }
            } else {
              ScrollView {
                LazyVStack(spacing: 0) {
                  ForEach(sorted) { event in
                    row(event, at: tick.date)
                    Divider()
                  }
                }
              }
            }
          }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          Divider()
          VStack(alignment: .leading, spacing: 16) {
            focus(day: day, next: next)
            TodayReminders(day: day)
          }.frame(width: 260)
        }
      }.padding(.horizontal, 24).padding(.vertical, 14)
        .onChange(of: day, initial: true) { _, value in
          if nav.page == .today { apple.show(value, weekly: true) }
        }
    }
  }

  private func row(_ o: Occurrence, at now: Date) -> some View {
    let item = o.item
    let active = !item.allDay && o.start <= now && now < o.end && item.status != .completed
    let time = o.start.formatted(date: .omitted, time: .shortened)
    let color = Color(hex: item.color ?? store.data.palette?[item.category.rawValue] ?? item.category.hex)
    return Button { nav.present(.details(o)) } label: {
      HStack(spacing: 12) {
        Text(item.allDay ? "종일" : (Dates.local.isDate(o.start, inSameDayAs: now) ? time : "전날부터"))
          .font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 82, alignment: .leading)
        Capsule().fill(color).frame(width: 4, height: 26)
        Text(item.title).lineLimit(2).strikethrough(item.status == .completed)
        Spacer()
        if active { Text("진행 중").font(.caption.bold()).foregroundStyle(accent) }
        if o.externalID != nil { Image(systemName: "calendar").foregroundStyle(.secondary) }
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
      }.padding(.vertical, 10).contentShape(Rectangle())
    }.buttonStyle(.plain)
      .contextMenu { EventActions(item: item, occurrence: o, open: nav.present) }
  }

  private func focus(day: Date, next: Date) -> some View {
    let saved = store.data.logs.filter { $0.date >= day && $0.date < next }.reduce(0) { $0 + $1.seconds }
    let clock = store.data.clock
    return VStack(alignment: .leading, spacing: 10) {
      Label("오늘 집중 시간", systemImage: "timer").font(.headline)
      TimelineView(.periodic(from: .now, by: clock?.started == nil ? 60 : 1)) { tick in
        let live = clock?.live(from: day, to: min(next, tick.date)) ?? 0
        Text(stopwatch(saved + live)).font(.system(size: 34, weight: .medium, design: .rounded))
          .monospacedDigit().rollingNumber((saved + live).rounded(.down))
      }
      if let book = clock?.studyBook { Text(book.title).lineLimit(2).foregroundStyle(.secondary) }
      Button(clock == nil ? "책장에서 공부 시작" : "Focus 타이머 보기") { nav.page = .focus }
        .plannerPrimary()
    }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
      .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
  }
}

private struct CountdownStrip: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject private var apple: AppleCalendar
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var nav: Navigation
  let day: Date

  var body: some View {
    let rows = Countdown.upcoming(apple.visible(store.data.entries), today: day)
    if !rows.isEmpty {
      ScrollView(.horizontal) {
        LazyHStack(spacing: 8) {
          ForEach(rows) { row in
            Button { nav.jump(to: row.start) } label: {
              HStack(spacing: 8) {
                Text(row.label).bold().monospacedDigit().foregroundStyle(accent)
                Text(row.entry.title).lineLimit(1).frame(maxWidth: 180)
                Text(row.start.formatted(.dateTime.month().day())).font(.caption).foregroundStyle(.secondary)
              }.padding(.horizontal, 12).padding(.vertical, 8)
                .background(accent.opacity(0.1), in: Capsule())
            }.buttonStyle(.plain).help("달력에서 보기 · " + row.entry.title)
          }
        }
      }.frame(height: 40)
    }
  }
}
