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
    guard viewport.contains(point),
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
    var settling = false
    var opacity = 1.0
  }
  @Published var card: Card?

  func follow(_ value: DragGesture.Value, entry: Entry, bounds: CGRect, start: Date?) {
    var current = card ?? Card(entry: entry, rect: bounds)
    if current.settling || current.entry.id != entry.id { current = Card(entry: entry, rect: bounds) }
    current.rect = bounds.offsetBy(dx: value.translation.width, dy: value.translation.height)
    current.start = start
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

struct DragPreview: View {
  @ObservedObject var lift: CalendarLift
  @EnvironmentObject private var store: Store
  private var motion = PlannerMotion()
  private var reduce: Bool { !motion.enabled }
  var body: some View {
    if let card = lift.card {
      let e = card.entry
      let color = Color(hex: e.color ?? store.data.palette?[e.category.rawValue] ?? e.category.hex)
      let width = max(88, card.rect.width)
      let height = max(24, card.rect.height)
      HStack(spacing: 5) {
        Capsule().fill(color).frame(width: 4)
        if !e.allDay, let start = card.start {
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
  private var motion = PlannerMotion()
  private var reduce: Bool { !motion.enabled }
  @GestureState private var dragging = false
  @LocalState private var bounds = CGRect.zero
  let entry: Entry
  var occurrence: Occurrence? = nil
  var timetable: ((DragGesture.Value) -> CalendarShift?)? = nil

  private func shift(_ value: DragGesture.Value) -> CalendarShift? {
    if let timetable { return timetable(value) }
    guard let occurrence, let source = nav.day(at: value.startLocation),
      let destination = nav.day(at: value.location) else { return nil }
    return CalendarShift(occurrence, from: source, to: destination)
  }

  func body(content: Content) -> some View {
    content.opacity(dragging ? 0.28 : 1)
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
            nav.lift.follow(value, entry: entry, bounds: bounds,
              start: shift(value)?.start ?? occurrence?.start)
          }
          .onEnded { value in
            var target: UUID?
            defer {
              nav.dragDay = nil
              nav.lift.finish(nav: nav, target: target, origin: bounds, reduce: reduce)
            }
            if let move = shift(value) {
              if move.event.externalID != nil {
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
          nav.lift.card = nil
        }
      }
      .onChange(of: dragging) { _, active in
        if !active && nav.lift.card?.settling == false {
          nav.dragDay = nil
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
    guard page == .calendar, calendarMode == 2 || viewport.contains(point) else { return nil }
    return bars.last { $0.rect.contains(point) }
  }
}
