import SwiftUI

struct WeekTimetable: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject var nav: Navigation
  @EnvironmentObject var store: Store
  let first: Date
  let items: [Occurrence]
  @LocalState private var viewport = CGRect.zero
  @GestureState private var range: Slot?
  private struct Slot {
    let day: Date
    let start: Int
    let end: Int
  }
  private let hourHeight: CGFloat = 72

  var body: some View {
    let weekdays = Dates.weekdayLabels(from: first)
    GeometryReader { geometry in
      let width = max(1, (geometry.size.width - 54) / 7)
      VStack(spacing: 0) {
        HStack(spacing: 0) {
          Text("종일").font(.caption).foregroundStyle(.secondary).frame(width: 54)
          ForEach(0..<7, id: \.self) { i in
            let day = Dates.add(i, to: first)
            heading(day, weekday: weekdays[i], width: width)
          }
        }
        Divider()
        ScrollViewReader { reader in
          ScrollView {
            HStack(alignment: .top, spacing: 0) {
              VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { hour in
                  Text(String(format: "%02d:00", hour)).font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary).frame(width: 54, height: hourHeight, alignment: .top)
                    .id(hour)
                }
              }
              ForEach(0..<7, id: \.self) { i in
                column(Dates.add(i, to: first), width: width)
              }
            }
          }.background {
            GeometryReader { proxy in
              Color.clear.onChange(of: proxy.frame(in: .named("planner")), initial: true) { _, rect in
                viewport = rect
              }
            }
          }.onAppear { reader.scrollTo(8, anchor: .top) }
        }
      }
      .onPreferenceChange(BarFrames.self) { nav.bars = $0 }
      .onDisappear { nav.bars = [] }
    }
  }

  private func heading(_ day: Date, weekday: String, width: CGFloat) -> some View {
    let events = items.filter {
      $0.item.allDay && $0.start < Dates.add(1, to: day) && $0.lastDay(in: Dates.local) >= day
    }
    return VStack(spacing: 4) {
      Button { nav.present(.day(day)) } label: {
        Text("\(weekday)  \(Dates.local.component(.day, from: day))")
          .font(.headline).foregroundStyle(Dates.local.isDateInToday(day) ? accent : Color.primary)
      }.buttonStyle(.plain).help("하루 일정 모두 보기")
      HStack(spacing: 2) {
        if let event = events.first {
          tile(event, day: day, columnWidth: width, width: max(1, width - (events.count > 1 ? 34 : 6)), height: 22, timed: false)
          if events.count > 1 {
            Button("+\(events.count - 1)") { nav.present(.day(day)) }.buttonStyle(.plain).font(.caption)
          }
        } else {
          Button { nav.new(day) } label: {
            Image(systemName: "plus").frame(width: width, height: 22)
          }.buttonStyle(.plain).foregroundStyle(.secondary).help("종일 일정 추가")
        }
      }
    }.frame(width: width, height: 62).clipped()
      .background(nav.markedDay == day ? accent.opacity(0.12) : Color.clear)
      .onHover { if $0 { nav.hoverDay = day } else if nav.hoverDay == day { nav.hoverDay = nil } }
      .contextMenu { dayCommands(day) }
  }

  @ViewBuilder private func dayCommands(_ day: Date) -> some View {
    Button("새 일정…") { nav.new(day) }
    Button("여기에 붙여넣기") { nav.pasteEvents(day, store: store) }.disabled(!nav.canPasteEvents)
  }

  private func slot(_ value: DragGesture.Value, day: Date) -> Slot {
    let a = min(95, max(0, Int(value.startLocation.y * 4 / hourHeight)))
    let b = min(96, max(0, Int((value.location.y * 4 / hourHeight).rounded())))
    return Slot(day: day, start: min(a, b) * 15, end: max(min(a, b) + 1, max(a, b)) * 15)
  }

  private func rangeGesture(_ day: Date) -> some Gesture {
    DragGesture(minimumDistance: 5)
      .updating($range) { value, current, _ in current = slot(value, day: day) }
      .onEnded { value in
        let span = slot(value, day: day)
        if let draft = Layout.rangeDraft(day: day, from: span.start, to: span.end) {
          nav.present(.newEvent(draft))
        } else { store.message = "이 날짜에 존재하지 않는 시각입니다." }
      }
  }

  private func column(_ day: Date, width: CGFloat) -> some View {
    ZStack(alignment: .topLeading) {
      VStack(spacing: 0) {
        ForEach(0..<24, id: \.self) { hour in
          let draft = Layout.hourlyDraft(day: day, hour: hour)
          Button {
            if let draft { nav.present(.newEvent(draft)) }
          } label: {
            Rectangle().fill(draft == nil ? Color.secondary.opacity(0.15) : Color.clear)
              .frame(width: width, height: hourHeight).contentShape(Rectangle())
              .overlay(alignment: .top) { Divider() }
          }.buttonStyle(.plain).disabled(draft == nil).accessibilityLabel("\(hour)시 일정 추가")
        }
      }.highPriorityGesture(rangeGesture(day))
        .contextMenu { dayCommands(day) }
      if let range, range.day == day {
        RoundedRectangle(cornerRadius: 5).fill(accent.opacity(0.22))
          .overlay { RoundedRectangle(cornerRadius: 5).stroke(accent) }
          .frame(width: width, height: CGFloat(range.end - range.start) * hourHeight / 60)
          .overlay(alignment: .top) {
            Text(String(format: "%02d:%02d–%02d:%02d", range.start / 60, range.start % 60,
              range.end / 60, range.end % 60)).font(.caption.monospacedDigit()).minimumScaleFactor(0.6)
          }
          .offset(y: CGFloat(range.start) * hourHeight / 60).allowsHitTesting(false)
      }
      ForEach(Layout.timed(items, day: day)) { block in
        let lane = width / CGFloat(block.width)
        tile(block.event, day: day, columnWidth: width, width: max(1, lane - 2),
          height: CGFloat(block.bottom - block.top) * hourHeight / 60 - 1, timed: true)
          .offset(x: CGFloat(block.lane) * lane + 1, y: CGFloat(block.top) * hourHeight / 60)
      }
    }.frame(width: width, height: hourHeight * 24, alignment: .topLeading)
      .onHover { if $0 { nav.hoverDay = day } else if nav.hoverDay == day { nav.hoverDay = nil } }
      .background(Dates.local.isDateInToday(day) ? accent.opacity(0.045) : .clear)
      .overlay(alignment: .leading) { Divider() }
  }

  private func tile(_ o: Occurrence, day: Date, columnWidth: CGFloat, width: CGFloat, height: CGFloat, timed: Bool) -> some View {
    let e = o.item
    let color = Color(hex: e.color ?? store.data.palette?[e.category.rawValue] ?? e.category.hex)
    let time = o.start.formatted(date: .omitted, time: .shortened) + " – "
      + o.end.formatted(date: .omitted, time: .shortened)
    let label = Group {
      VStack(alignment: .leading, spacing: 2) {
        Text(e.title).font(.callout.weight(.medium)).lineLimit(height > 60 ? 2 : 1)
          .strikethrough(e.status == .completed || e.status == .cancelled)
        if timed && height > 40 {
          Text(time).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
      }.padding(.horizontal, 5).padding(.vertical, 2)
        .frame(width: width, height: height, alignment: .topLeading).clipped()
        .background(color.opacity(0.16)).overlay(alignment: .leading) { color.frame(width: 3) }
        .clipShape(RoundedRectangle(cornerRadius: 4)).contentShape(Rectangle())
    }
    return label.onTapGesture { nav.tapEvent(o) }
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { nav.present(.details(o)) }
      .modifier(MoveEntry(entry: e, occurrence: o, timed: timed, tileDay: day, timetable: { value, edge in
        let point = value.location
        let column = (point.x - viewport.minX - 54) / columnWidth
        guard column >= 0, column < 7 else { return nil }
        if timed {
          guard viewport.contains(point) else { return nil }
        } else {
          guard point.y < viewport.minY, point.y >= viewport.minY - 63 else { return nil }
        }
        let minutes = timed ? Int((value.translation.height / hourHeight * 4).rounded()) * 15 : 0
        return CalendarShift(o, from: day, to: Dates.add(Int(column), to: first), minutes: minutes, edge: edge)
      }))
      .background {
        GeometryReader { proxy in
          Color.clear.preference(key: BarFrames.self, value: [
            CalendarBar(rect: proxy.frame(in: .named("planner")).intersection(timed ? viewport :
              CGRect(x: viewport.minX, y: viewport.minY - 63, width: viewport.width, height: 63)), event: o)
          ])
        }
      }
      .help(o.preview)
      .contextMenu { CalendarCommands(event: o); EventActions(item: e, occurrence: o, open: nav.present) }
  }
}
