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

struct MoveEntry: ViewModifier {
  @EnvironmentObject var nav: Navigation
  @EnvironmentObject var store: Store
  let entry: Entry
  var occurrence: Occurrence? = nil

  func body(content: Content) -> some View {
    content.highPriorityGesture(
      DragGesture(minimumDistance: 5, coordinateSpace: .named("planner"))
        .onChanged { value in
          let day = nav.day(at: value.location)
          if nav.dragDay != day { nav.dragDay = day }
        }
        .onEnded { value in
          defer { nav.dragDay = nil }
          guard let destination = nav.day(at: value.location),
            var latest = store.data.entries.first(where: { $0.id == entry.id })
          else { return }
          let source = nav.day(at: value.startLocation)
          if let occurrence, occurrence.seriesStart != nil {
            guard let source, source != destination else { return }
            var single = occurrence.detached()
            Layout.move(&single, from: source, to: destination)
            _ = store.changeOccurrence(occurrence, to: single)
            return
          }
          Layout.move(&latest, from: source, to: destination)
          _ = store.save(latest, replacing: entry)
        }
    )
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
    guard page == .calendar, calendarMode != 2, viewport.contains(point) else { return nil }
    return bars.last { $0.rect.contains(point) }
  }
}
