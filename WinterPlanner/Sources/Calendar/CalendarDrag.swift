import SwiftUI

// The shelf and the scrolled calendar share this window coordinate space.
struct WeekFrames: PreferenceKey {
  static let defaultValue: [Date: CGRect] = [:]
  static func reduce(value: inout [Date: CGRect], nextValue: () -> [Date: CGRect]) {
    value.merge(nextValue()) { _, new in new }
  }
}

extension Navigation {
  func day(at point: CGPoint) -> Date? {
    guard !pageMoving, page == .calendar, calendarMode != 2, viewport.contains(point),
      let (week, frame) = weekFrames.first(where: { $0.value.contains(point) }),
      frame.width > 0
    else { return nil }
    let column = min(6, max(0, Int((point.x - frame.minX) * 7 / frame.width)))
    return Dates.add(column, to: week)
  }
}

// Only this overlay observes per-pixel updates. The calendar itself only needs
// to redraw when the pointer crosses a day boundary.
final class CalendarLift: ObservableObject {
  struct Card {
    let id = UUID()
    let entry: Entry
    var rect: CGRect
    var start: Date?
    var resizing = false
    var copying = false
    var settling = false
    var opacity = 1.0
  }
  struct TrashHint: Equatable {
    let text: String
    let allowed: Bool
  }
  @Published var trashHint: TrashHint?
  @Published var card: Card?

  func follow(_ value: DragGesture.Value, entry: Entry, bounds: CGRect, start: Date?,
    resizing: Bool = false, copying: Bool = false) {
    var current = card ?? Card(entry: entry, rect: bounds)
    if current.settling || current.entry.id != entry.id { current = Card(entry: entry, rect: bounds) }
    current.rect = bounds.offsetBy(dx: value.translation.width, dy: value.translation.height)
    current.start = start
    current.resizing = resizing
    current.copying = copying
    card = current
  }

  func finish(nav: Navigation, target: UUID?, origin: CGRect, reduce: Bool) {
    guard var current = card, !current.settling else { return }
    if reduce { card = nil; return }
    current.settling = true
    card = current
    let id = current.id
    // Wait for SwiftUI to publish the new lane's frame after saving.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self, weak nav] in
      guard let self, self.card?.id == id else { return }
      let frames = nav?.bars.filter { $0.event.item.id == target } ?? []
      let point = current.rect
      let destination = frames.min {
        hypot($0.rect.midX - point.midX, $0.rect.midY - point.midY)
          < hypot($1.rect.midX - point.midX, $1.rect.midY - point.midY)
      }?.rect
      withAnimation(.snappy(duration: 0.19)) {
        self.card?.rect = destination ?? (target == nil ? origin : point)
      }
      withAnimation(.easeOut(duration: 0.11).delay(0.08)) { self.card?.opacity = 0 }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
        if self.card?.id == id { self.card = nil }
      }
    }
  }
}

extension Navigation {
  func trashHint(for event: Occurrence?, copying: Bool) -> CalendarLift.TrashHint {
    if copying { return .init(text: "⌥를 놓으면 휴지통으로 이동", allowed: false) }
    if event?.externalID != nil { return .init(text: "외부 일정은 원본에서 관리", allowed: false) }
    if event?.seriesStart != nil { return .init(text: "반복 범위 선택…", allowed: true) }
    let count = event.map { group(for: $0).count } ?? 1
    return .init(text: count > 1 ? "\(count)개 휴지통으로 이동" : "휴지통으로 이동", allowed: true)
  }

  func dropInTrash(_ item: Entry, event: Occurrence?, copying: Bool, store: Store) -> Bool {
    guard !copying, event?.externalID == nil else { return false }
    if let event, event.seriesStart != nil {
      trashSeries = event
      return false
    }
    guard item.frequency == .none else { return false }
    if let event {
      let rows = group(for: event)
      if rows.count > 1 {
        guard rows.allSatisfy(\.selectable), store.batch(rows.map(\.item), to: []) else { return false }
        selection = []
        return true
      }
    }
    guard store.delete(item) else { return false }
    selection.removeAll { $0.item.id == item.id }
    return true
  }
}

struct DragPreview: View {
  @ObservedObject var lift: CalendarLift
  @EnvironmentObject private var nav: Navigation
  @EnvironmentObject private var store: Store
  var motion = PlannerMotion()
  private var reduce: Bool { !motion.enabled }
  var body: some View {
    if let hint = lift.trashHint {
      Label(hint.text, systemImage: hint.allowed ? "trash.fill" : "nosign")
        .font(.callout.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
        .foregroundStyle(.white).background(hint.allowed ? Color.red : Color.gray, in: Capsule())
        .fixedSize().shadow(radius: 4)
        .position(x: max(116, nav.trashFrame.midX), y: nav.trashFrame.minY - 24)
    } else if let card = lift.card {
      let e = card.entry
      let color = Color(hex: e.color ?? store.data.palette?[e.category.rawValue] ?? e.category.hex)
      let width = max(88, card.rect.width)
      let height = max(24, card.rect.height)
      HStack(spacing: 5) {
        Capsule().fill(color).frame(width: 4)
        if card.copying { Image(systemName: "plus.circle.fill") }
        if card.resizing, let endpoint = card.start {
          Text(endpoint.formatted(date: .numeric, time: e.allDay ? .omitted : .shortened))
            .font(.caption.monospacedDigit()).fixedSize()
        } else if !e.allDay, let start = card.start {
          Text(start, style: .time).font(.caption.monospacedDigit()).fixedSize()
        }
        Text(e.title).font(.callout.weight(.semibold)).lineLimit(height > 55 ? 2 : 1)
        Spacer(minLength: 0)
      }.padding(5).frame(width: width, height: height)
        .background(color.opacity(0.18)).background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).stroke(color.opacity(0.7)) }
        .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
        .scaleEffect(reduce || card.settling ? 1 : 1.035)
        .animation(reduce ? nil : .smooth(duration: 0.15), value: card.settling)
        .opacity(card.opacity)
        .position(x: card.rect.minX + width / 2, y: card.rect.minY + height / 2)
        .transition(reduce ? .identity : .scale(scale: 0.98).combined(with: .opacity))
    }
  }
}

struct MoveEntry: ViewModifier {
  @EnvironmentObject var nav: Navigation
  @EnvironmentObject var store: Store
  var motion = PlannerMotion()
  private var reduce: Bool { !motion.enabled }
  @GestureState private var dragging = false
  @LocalState private var bounds = CGRect.zero
  let entry: Entry
  var occurrence: Occurrence? = nil
  var timed = false
  var tileDay: Date? = nil
  var timetable: ((DragGesture.Value, CalendarShift.Edge?) -> CalendarShift?)? = nil

  private func shift(_ value: DragGesture.Value, edge: CalendarShift.Edge?) -> CalendarShift? {
    if let timetable { return timetable(value, edge) }
    guard let occurrence, let source = nav.day(at: value.startLocation),
      let destination = nav.day(at: value.location) else { return nil }
    return CalendarShift(occurrence, from: source, to: destination, edge: edge)
  }

  private func edge(_ value: DragGesture.Value, _ event: Occurrence) -> CalendarShift.Edge? {
    guard event.externalID == nil, nav.group(for: event).count == 1 else { return nil }
    let point = value.startLocation
    let day = tileDay ?? nav.day(at: point)
    guard let day else { return nil }
    let inset = min(7, (timed ? bounds.height : bounds.width) / 4)
    if Dates.local.isDate(day, inSameDayAs: event.start),
       timed ? point.y <= bounds.minY + inset : point.x <= bounds.minX + inset { return .start }
    if Dates.local.isDate(day, inSameDayAs: event.lastDay(in: Dates.local)),
       timed ? point.y >= bounds.maxY - inset : point.x >= bounds.maxX - inset { return .end }
    return nil
  }

  func body(content: Content) -> some View {
    content.overlay {
      if let occurrence, nav.selection.contains(where: { $0.id == occurrence.id }) {
        RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
      }
    }.opacity(dragging ? 0.28 : 1)
      .background {
        GeometryReader { geometry in
          let frame = geometry.frame(in: .named("planner"))
          Color.clear.onChange(of: frame, initial: true) { _, value in bounds = value }
        }
      }
      .highPriorityGesture(
        DragGesture(minimumDistance: 5, coordinateSpace: .named("planner"))
          .updating($dragging) { _, active, _ in active = true }
          .onChanged { value in
            let day = nav.day(at: value.location)
            if nav.dragDay != day { nav.dragDay = day }
            let copying = NSEvent.modifierFlags.contains(.option)
            let hint = nav.trashFrame.contains(value.location) ? nav.trashHint(for: occurrence, copying: copying) : nil
            if nav.lift.trashHint != hint { nav.lift.trashHint = hint }
            let edge = copying ? nil : occurrence.flatMap { self.edge(value, $0) }
            let move = shift(value, edge: edge)
            if let edge, let occurrence {
              let endpoint = edge == .start ? move?.start ?? occurrence.start : move?.end ?? occurrence.end
              nav.lift.follow(value, entry: entry, bounds: bounds, start: endpoint, resizing: true)
            } else {
              nav.lift.follow(value, entry: entry, bounds: bounds,
                start: move?.start ?? occurrence?.start, copying: copying)
            }
          }
          .onEnded { value in
            var target: UUID?
            defer {
              nav.dragDay = nil
              nav.lift.finish(nav: nav, target: target, origin: bounds, reduce: reduce)
            }
            let copy = NSEvent.modifierFlags.contains(.option)
            nav.lift.trashHint = nil
            if nav.trashFrame.contains(value.location) {
              if nav.dropInTrash(entry, event: occurrence, copying: copy, store: store) || nav.trashSeries != nil {
                nav.lift.card = nil
              }
              return
            }
            let edge = copy ? nil : occurrence.flatMap { self.edge(value, $0) }
            if let move = shift(value, edge: edge) {
              let group = nav.group(for: move.event)
              if copy || group.count > 1 {
                target = nav.applyGroup(group, days: move.days, minutes: move.minutes, copy: copy, store: store)
              } else if move.event.externalID != nil {
                nav.present(.externalMove(move))
              } else {
                target = move.saveLocal(store)
              }
            } else if occurrence == nil, let destination = nav.day(at: value.location) {
              var updated = entry
              Layout.move(&updated, from: nil, to: destination)
              if store.save(updated, replacing: entry) { target = entry.id }
            }
          }
      )
      .onDisappear {
        if dragging && nav.lift.card?.entry.id == entry.id && nav.lift.card?.settling == false {
          nav.dragDay = nil
          nav.lift.trashHint = nil
          nav.lift.card = nil
        }
      }
      .onChange(of: dragging) { _, active in
        if !active && nav.lift.card?.settling == false {
          nav.dragDay = nil
          nav.lift.trashHint = nil
          nav.lift.card = nil
        }
      }
  }
}
// SwiftUI on macOS 26 routes scroll-view taps through gesture recognizers.
// Calling the hit view's mouseDown directly bypasses those recognizers.
// Track the actual visible event bounds, including scrolling and multi-week spans.
struct CalendarBar: Equatable {
  let rect: CGRect
  let event: Occurrence
  static func == (a: Self, b: Self) -> Bool {
    a.rect == b.rect && a.event.id == b.event.id && a.event.item == b.event.item
      && a.event.end == b.event.end && a.event.externalModified == b.event.externalModified
      && a.event.externalWritable == b.event.externalWritable
      && a.event.externalSource == b.event.externalSource
  }
}

struct BarFrames: PreferenceKey {
  static let defaultValue: [CalendarBar] = []
  static func reduce(value: inout [CalendarBar], nextValue: () -> [CalendarBar]) {
    value.append(contentsOf: nextValue())
  }
}

extension Navigation {
  func bar(at point: CGPoint) -> CalendarBar? {
    guard !pageMoving, page == .calendar, calendarMode == 2 || viewport.contains(point) else { return nil }
    return bars.last { $0.rect.contains(point) }
  }
}

extension Navigation {
  func group(for event: Occurrence) -> [Occurrence] {
    selection.contains { $0.id == event.id } ? selection : [event]
  }

  func selectEvent(_ event: Occurrence) {
    guard event.selectable else { return }
    if let index = selection.firstIndex(where: { $0.id == event.id }) {
      selection.remove(at: index)
    } else {
      selection.append(event)
    }
  }

  @MainActor func tapEvent(_ event: Occurrence) {
    if NSEvent.modifierFlags.contains(.command) && event.selectable {
      selectEvent(event)
    } else {
      present(.details(event))
    }
  }

  @MainActor func copyEvents(_ events: [Occurrence]) {
    guard !events.isEmpty else { return }
    // Keep personal data in memory. The pasteboard holds only a private marker.
    let board = NSPasteboard.general
    board.clearContents()
    guard board.setString(UUID().uuidString, forType: .init("io.github.lunarjg.planner-events")) else { return }
    copied = events
    copyRevision = board.changeCount
  }

  @MainActor var canPasteEvents: Bool {
    !copied.isEmpty && copyRevision == NSPasteboard.general.changeCount
  }

  @MainActor func pasteEvents(_ day: Date, store: Store) {
    guard canPasteEvents, let first = copied.map(\.start).min() else { return }
    _ = applyGroup(copied, days: Dates.days(first, day), minutes: 0, copy: true, store: store)
  }

  func applyGroup(_ group: [Occurrence], days: Int, minutes: Int, copy: Bool, store: Store) -> UUID? {
    guard let rows = Occurrence.translated(group, days: days, minutes: minutes, copy: copy) else {
      store.message = "이 시간으로 옮길 수 없습니다. 날짜와 시간을 확인하세요."
      return nil
    }
    guard store.batch(copy ? [] : group.map(\.item), to: rows) else { return nil }
    selection = []
    return rows.first?.id
  }
}

extension Occurrence {
  var preview: String {
    let format: Date.FormatStyle.TimeStyle = item.allDay ? .omitted : .shortened
    let a = start.formatted(date: .abbreviated, time: format)
    let b = end.formatted(date: .abbreviated, time: format)
    let note = externalID == nil ? String(item.notes.prefix(180)) : externalSource
    return [item.title, a == b ? a : a + " – " + b, note,
      selectable ? "⌘클릭으로 선택 · ⌥드래그로 복제" : ""].filter { !$0.isEmpty }.joined(separator: "\n")
  }
}

struct CalendarCommands: View {
  @EnvironmentObject var nav: Navigation
  let event: Occurrence
  var body: some View {
    Button("일정 복사") { nav.copyEvents(nav.group(for: event)) }
    if event.selectable {
      Button(nav.selection.contains { $0.id == event.id } ? "선택 해제" : "선택에 추가") {
        nav.selectEvent(event)
      }
    }
    Divider()
  }
}
