import SwiftUI

struct CalendarView: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject var apple: AppleCalendar
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @AppStorage("textSize") var size = 13.0
  @AppStorage("maxRows") var maxRows = 4
  var external: [Occurrence] = []
  var body: some View {
    let c = Dates.local
    let weeks = Dates.weeks(nav.date, weekly: nav.weekly)
    let first = weeks[0]
    let last = Dates.add(7, to: weeks.last!)
    let items =
      apple.visible(store.data.entries).flatMap { Layout.occurrences($0, from: first, to: last) } + external
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text(nav.date.formatted(.dateTime.year())).rollingNumber(Double(c.component(.year, from: nav.date))).font(.subheadline.weight(.semibold))
            .foregroundStyle(accent)
          sectionTitle(
            nav.weekly
              ? first.formatted(.dateTime.month(.abbreviated).day()) + " – "
                + Dates.add(6, to: first).formatted(.dateTime.month(.abbreviated).day())
              : nav.date.formatted(.dateTime.month(.wide)))
            .plannerArrival(first, style: .horizontal)
        }
        Spacer()
        Button(action: nav.openMonth) {
          Label("큰 달력", systemImage: "arrow.up.left.and.arrow.down.right")
        }.buttonStyle(.bordered)
          .help("크기 조절이 가능한 월간 달력 열기 (⌘⇧J)")
        Picker("달력 보기", selection: $nav.calendarMode) {
          Text("월간").tag(0)
          Text("주간").tag(1)
          Text("시간표").tag(2)
        }.pickerStyle(.segmented).labelsHidden().frame(width: 184)
        HStack(spacing: 12) {
          Button {
            shift(-1)
          } label: {
            Image(systemName: "chevron.left")
          }.accessibilityLabel("Previous")
          Button("오늘") { nav.date = Date() }
          Button {
            shift(1)
          } label: {
            Image(systemName: "chevron.right")
          }.accessibilityLabel("Next")
        }.buttonStyle(.plain).padding(.horizontal, 13).padding(.vertical, 8).plannerGlass()
      }.padding(.horizontal, 22).padding(.vertical, 10)
      if !nav.selection.isEmpty {
        HStack {
          Text("\(nav.selection.count)개 선택").font(.callout.bold())
          Text("선택한 일정을 드래그해 함께 이동").foregroundStyle(.secondary)
          Spacer()
          Button("복사") { nav.copyEvents(nav.selection) }
          Button("휴지통으로 이동", role: .destructive) {
            if store.batch(nav.selection.map(\.item), to: []) { nav.selection = [] }
          }
          Button("선택 해제") { nav.selection = [] }
        }.padding(.horizontal, 22).padding(.bottom, 6)
      }
      VStack(spacing: 0) {
        if nav.calendarMode == 2 {
          WeekTimetable(first: first, items: items)
            .onAppear { nav.weekFrames = [:] }
        } else {
          HStack(spacing: 0) {
            ForEach(["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"], id: \.self) { name in
              Text(name).font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundStyle(
                .secondary
              ).padding(.leading, 9).frame(maxWidth: .infinity, alignment: .leading)
            }
          }.padding(.vertical, 7)
          GeometryReader { g in
            let h = max(g.size.height / Double(weeks.count), 30 + 3 * (size + 9))
            ScrollView(.vertical) {
              VStack(spacing: 0) {
                ForEach(weeks, id: \.self) { w in
                  WeekRow(
                    week: w, spans: Layout.lanes(items, week: w), width: g.size.width, height: h,
                    font: size, limit: maxRows
                  )
                  .background(
                    GeometryReader { geometry in
                      Color.clear.preference(
                        key: WeekFrames.self, value: [w: geometry.frame(in: .named("planner"))])
                    })
                }
              }
            }.scrollBounceBehavior(.basedOnSize)
              .onPreferenceChange(BarFrames.self) { nav.bars = $0 }
              .onDisappear { nav.bars = [] }
              .onPreferenceChange(WeekFrames.self) { nav.weekFrames = $0 }
              .onChange(of: g.frame(in: .named("planner")), initial: true) { _, rect in
                nav.viewport = rect
              }
          }
        }
      }
      .plannerArrival(first, style: .fade)
      .plannerArrival(nav.calendarMode, style: .fade)
    }
    .environment(\.calendar, c)
    .onChange(of: first) { nav.selection = []; nav.hoverDay = nil }
    .onChange(of: nav.calendarMode) { nav.selection = []; nav.hoverDay = nil }
    .onChange(of: items.map(\.item)) {
      if !nav.selection.isEmpty {
        nav.selection = nav.selection.filter { row in items.contains { $0.item == row.item } }
      }
    }
    .onDisappear { nav.selection = []; nav.hoverDay = nil }
  }
  func shift(_ n: Int) {
    nav.date = Dates.local.date(
      byAdding: nav.weekly ? .weekOfYear : .month, value: n, to: nav.date)!
  }
}

struct WeekRow: View {
  @Environment(\.plannerAccent) private var accent
  @Environment(\.colorScheme) private var scheme
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  let week: Date, spans: [Span], width: CGFloat, height: CGFloat, font: CGFloat, limit: Int
  var body: some View {
    let cw = width / 7
    let stride = font + 9
    let visible = max(1, min(limit, Int((height - 28) / stride)))
    ZStack(alignment: .topLeading) {
      HStack(spacing: 0) {
        ForEach(0..<7, id: \.self) { i in
          let d = Dates.add(i, to: week)
          let today = Dates.local.isDateInToday(d)
          let remaining = spans.filter {
            $0.lane >= visible && $0.column <= i && i < $0.column + $0.length
          }.count
          VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 1) {
              Text(String(Dates.local.component(.day, from: d))).font(
                .system(size: font + 1, weight: today ? .bold : .medium)
              ).monospacedDigit()
                .foregroundStyle(
                  today
                    ? (scheme == .dark ? Color.black : Color.white)
                    : (Dates.local.isDate(d, equalTo: nav.date, toGranularity: .month) || nav.weekly
                      ? Color.primary : Color.secondary)
                )
                .padding(.horizontal, 5).frame(minHeight: 21).background(
                  today ? accent : Color.clear, in: Capsule()
                ).padding(.top, 3).padding(.leading, 4)
              Spacer(minLength: 0)
              if remaining > 0 {
                Button("+\(remaining) more") { nav.present(.day(d)) }.buttonStyle(.plain)
                  .foregroundStyle(accent).font(.caption.weight(.medium)).padding(.trailing, 5)
              }
            }
            Spacer()
          }.frame(width: cw, height: height, alignment: .leading)
            .background(nav.dragDay == d ? accent.opacity(0.24) : Color.clear)
            .background(i >= 5 ? Color.secondary.opacity(0.045) : Color.clear)
            .overlay(alignment: .leading) { Rectangle().fill(Ink.rule).frame(width: 0.5) }
            .contentShape(Rectangle()).onTapGesture { nav.new(d) }
            .contextMenu {
              Button("새 일정…") { nav.new(d) }
              Button("여기에 붙여넣기") { nav.pasteEvents(d, store: store) }.disabled(!nav.canPasteEvents)
              Button("일정 목록…") { nav.present(.day(d)) }
            }
            .dropDestination(for: String.self) { payload, _ in drop(payload.first, at: d) }
        }
      }
      ForEach(spans.filter { $0.lane < visible }) { s in
        let o = s.occurrence
        let e = o.item
        let color = Color(
          hex: e.color ?? store.data.palette?[e.category.rawValue] ?? e.category.hex)
        let bar = HStack(spacing: 4) {
          Capsule().fill(color).frame(width: 3)
          if o.externalID != nil { Image(systemName: "calendar").font(.caption2) }
          if e.status == .tentative { Image(systemName: "circle.dashed").font(.caption2) }
          if e.status == .completed { Image(systemName: "checkmark").font(.caption2) }
          Text(
            (e.allDay ? "" : o.start.formatted(date: .omitted, time: .shortened) + " ") + e.title
          )
          .font(.system(size: font, weight: .medium)).lineLimit(1).strikethrough(
            e.status == .cancelled || e.status == .completed)
          Spacer(minLength: 0)
        }.padding(.horizontal, 4).frame(
          width: max(0, cw * Double(s.length) - 5), height: stride - 3
        )
        .background(color.opacity(0.17), in: RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle()).onTapGesture {
          nav.tapEvent(o)
        }
        .help(o.preview)
        bar.modifier(MoveEntry(entry: e, occurrence: o)).contextMenu {
          CalendarCommands(event: o)
          EventActions(item: e, occurrence: o, open: nav.present)
        }.background {
          GeometryReader { geometry in
            Color.clear.preference(key: BarFrames.self, value: [
              CalendarBar(rect: geometry.frame(in: .named("planner")), event: o)
            ])
          }
        }.offset(x: cw * Double(s.column) + 2, y: 27 + stride * Double(s.lane))
      }
    }.frame(width: width, height: height, alignment: .topLeading)
      .overlay(alignment: .top) { Rectangle().fill(Ink.rule).frame(height: 0.5) }
  }
  func drop(_ value: String?, at day: Date) -> Bool {
    guard let value else { return false }
    let parts = value.split(separator: "|")
    guard let key = parts.first, let id = UUID(uuidString: String(key)),
      var e = store.data.entries.first(where: { $0.id == id })
    else { return false }
    guard e.frequency == .none else { return false }
    let origin =
      parts.count == 2
      ? Double(parts[1]).flatMap { abs($0) < 7e9 ? Date(timeIntervalSinceReferenceDate: $0) : nil }
      : nil
    let original = e
    Layout.move(&e, from: origin, to: day)
    return store.save(e, replacing: original)
  }
}
