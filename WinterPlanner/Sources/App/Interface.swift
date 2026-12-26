import AppKit
import SwiftUI

typealias LocalState<Value> = SwiftUI.State<Value>

extension Color {
  init(hex: String) {
    let n = Int(hex, radix: 16) ?? 0x44885F
    self.init(
      red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255,
      blue: Double(n & 255) / 255)
  }
}
extension PlannerAccent {
  func display(_ scheme: ColorScheme) -> Color {
    let rgb = color(dark: scheme == .dark)
    return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
  }
}

private struct AccentKey: EnvironmentKey {
  static let defaultValue = PlannerAccent(nil).display(.light)
}

extension EnvironmentValues {
  var plannerAccent: Color {
    get { self[AccentKey.self] }
    set { self[AccentKey.self] = newValue }
  }
}

private struct PlannerTheme: ViewModifier {
  @AppStorage(PlannerAccent.key) private var selection = PlannerAccent.original
  @Environment(\.colorScheme) private var scheme
  func body(content: Content) -> some View {
    let accent = PlannerAccent(selection).display(scheme)
    content.environment(\.plannerAccent, accent).tint(accent)
  }
}

extension View {
  func plannerTheme() -> some View { modifier(PlannerTheme()) }
}

enum Ink {
  static let paper = Color(
    nsColor: NSColor(name: nil) {
      $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(white: 0.13, alpha: 1) : NSColor(red: 0.983, green: 0.980, blue: 0.964, alpha: 1)
    })
  static let rule = Color.secondary.opacity(0.20)
}
enum Page: String, CaseIterable {
  case calendar = "Calendar"
  case today = "Today"
  case plans = "Plans"
  case goals = "Goals"
  case projects = "Projects"
  case focus = "Focus"
  case stats = "Statistics"
}
enum Sheet: Identifiable {
  case newGoal(Goal)
  case goal(Goal)
  case newEvent(Entry)
  case textbook
  case event(Entry)
  case occurrence(Occurrence)
  case library(Bool)
  case day(Date)
  case newProject(Project)
  case project(Project)
  case external(Occurrence)
  case externalMove(CalendarShift)
  case newLog(WorkLog)
  case log(WorkLog)

  var detailDate: Date? {
    switch self {
    case .day(let date): return date
    case .externalMove(let move): return move.event.start
    case .external(let event): return event.start
    default: return nil
    }
  }

  static func details(_ occurrence: Occurrence) -> Sheet {
    if occurrence.externalID != nil { return .external(occurrence) }
    return occurrence.seriesStart == nil ? .event(occurrence.item) : .occurrence(occurrence)
  }

  var id: String {
    switch self {
    case .newGoal(let draft): return "newGoal" + draft.id.uuidString
    case .goal(let g): return "goal" + g.id.uuidString
    case .newEvent(let e): return "new" + e.id.uuidString
    case .occurrence(let o): return "occurrence" + o.id
    case .textbook: return "textbook"
    case .event(let e): return "event" + e.id.uuidString
    case .newProject(let draft): return "newProject" + draft.id.uuidString
    case .project(let p): return "project" + p.id.uuidString
    case .library(let trash): return trash ? "trash" : "search"
    case .day(let d): return "day" + String(d.timeIntervalSinceReferenceDate)
    case .externalMove(let move): return "move" + move.event.id
    case .external(let o): return o.id
    case .newLog(let draft): return "newLog" + draft.id.uuidString
    case .log(let log): return "log" + log.id.uuidString
    }
  }
}
final class Navigation: ObservableObject {
  var presentPinned: (Sheet) -> Bool = { _ in false }
  private(set) var presentationCount = 0
  func present(_ destination: Sheet) {
    presentationCount &+= 1
    if !presentPinned(destination) { sheet = destination }
  }
  var editorIsOpen: () -> Bool = { false }
  var undoEntry: () -> Void = {}
  @Published var inlineSettings = false
  var openSettings: () -> Void = {}
  var openPeriodSettings: () -> Void = {}
  @Published var selection: [Occurrence] = []
  var copied: [Occurrence] = []
  @Published var copyRevision = -1
  var hoverDay: Date?
  let lift = CalendarLift()
  var bars: [CalendarBar] = []
  var pageMoving = false
  var weekFrames: [Date: CGRect] = [:]
  var viewport = CGRect.zero
  var trashFrame = CGRect.zero
  @Published var trashSeries: Occurrence?
  @Published var dragDay: Date?
  @Published var page = Page.calendar
  @Published var showReminders = false
  @Published var date = Date() {
    didSet { markedDay = nil }
  }
  private(set) var markedDay: Date?
  @Published private(set) var jumpID = 0
  var revealCalendar: () -> Void = {}

  func jump(to target: Date) {
    selection = []
    hoverDay = nil
    date = Dates.local.startOfDay(for: target)
    markedDay = date
    page = .calendar
    jumpID &+= 1
  }

  @Published var calendarMode = 0
  var weekly: Bool { calendarMode != 0 }
  @Published private(set) var sheet: Sheet?
  var sheetBinding: Binding<Sheet?> {
    Binding(get: { self.sheet }, set: { self.sheet = $0 })
  }
  func dismissSheet() { sheet = nil }

  func new(_ date: Date? = nil) {
    var e = Entry()
    e.start = date.map { Dates.local.startOfDay(for: $0) }
    e.end = e.start
    if date == nil { e.status = .unscheduled }
    present(.newEvent(e))
  }
}
func menu<T: Choice & Hashable>(_ name: String, _ value: Binding<T>) -> some View {
  Picker(name, selection: value) { ForEach(Array(T.allCases)) { v in Text(v.rawValue).tag(v) } }
}
func addButton(_ title: String, _ action: @escaping () -> Void) -> some View {
  Button(action: action) { Label(title, systemImage: "plus").padding(.horizontal, 4) }.plannerPrimary()
}
func sectionTitle(_ title: String) -> some View {
  Text(title).font(.system(size: 27, weight: .bold)).tracking(-0.5)
}
func duration(_ seconds: Double) -> String {
  let minutes = max(0, Int(seconds) / 60)
  return minutes < 60 ? "\(minutes)m" : String(format: "%dh %02dm", minutes / 60, minutes % 60)
}
