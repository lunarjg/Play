import SwiftUI

extension Ink {
  static let panelShape = UnevenRoundedRectangle(
    topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
}

// Keep controls on a separate material layer. Calendar text and event colours
// remain on the user's chosen background.
private struct PlannerGlass: ViewModifier {
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.colorSchemeContrast) private var contrast
  let radius: CGFloat

  @ViewBuilder func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    if opaque || contrast == .increased {
      content.background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay { shape.strokeBorder(.secondary).allowsHitTesting(false) }
    } else {
      #if compiler(>=6.2)
      if #available(macOS 26.0, *) {
        content.glassEffect(.regular, in: shape)
      } else {
        content.background(.regularMaterial, in: shape)
      }
      #else
      content.background(.regularMaterial, in: shape)
      #endif
    }
  }
}

extension View {
  func plannerGlass(radius: CGFloat = 24) -> some View {
    modifier(PlannerGlass(radius: radius))
  }

  @ViewBuilder func plannerPrimary() -> some View {
    #if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      self.buttonStyle(.glassProminent)
    } else {
      self.buttonStyle(.borderedProminent)
    }
    #else
    self.buttonStyle(.borderedProminent)
    #endif
  }
}

extension Page {
  var tab: (title: String, icon: String) {
    switch self {
    case .today: return ("오늘", "sun.max")
    case .calendar: return ("달력", "calendar")
    case .plans: return ("계획", "checklist")
    case .goals: return ("목표", "target")
    case .projects: return ("프로젝트", "books.vertical")
    case .focus: return ("Focus", "timer")
    case .stats: return ("통계", "chart.bar")
    }
  }
}

// Accept the first click without asking AppKit to bring the desktop calendar forward.
final class SettingsGearButton: NSButton {
  var open: () -> Void = {}
  @objc func invokeSettings() { open() }

  private var onDesktop: Bool {
    guard let window else { return false }
    return window.level.rawValue < NSWindow.Level.normal.rawValue
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool {
    onDesktop || super.shouldDelayWindowOrdering(for: event)
  }
  override func mouseDown(with event: NSEvent) {
    if onDesktop { NSApp.preventWindowOrdering() }
    super.mouseDown(with: event)
  }
}

private struct SettingsGear: NSViewRepresentable {
  let action: () -> Void
  @Environment(\.isEnabled) private var enabled

  func makeNSView(context: Context) -> SettingsGearButton {
    let button = SettingsGearButton(frame: .zero)
    button.title = ""
    button.isBordered = false
    button.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "설정")
    button.imagePosition = .imageOnly
    button.toolTip = "설정 (⌘,)"
    button.target = button
    button.action = #selector(SettingsGearButton.invokeSettings)
    return button
  }

  func updateNSView(_ button: SettingsGearButton, context: Context) {
    button.open = action
    button.isEnabled = enabled
  }
}

struct PlannerToolbar: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject private var nav: Navigation
  @EnvironmentObject private var store: Store
  var motion = PlannerMotion()
  @Namespace private var selection
  @LocalState private var taps: [Page: Int] = [:]

  var body: some View {
    HStack(spacing: 12) {
      ViewThatFits(in: .horizontal) {
        tabs(labels: true)
        tabs(labels: false)
      }
      Spacer(minLength: 0)
      Button { nav.new(nav.page == .today ? Date() : nav.date) } label: {
        Label("새 일정", systemImage: "plus").fontWeight(.semibold)
      }.controlSize(.large).plannerPrimary().fixedSize()
      HStack(spacing: 0) {
        QuickScheduleButton()
        Button { nav.present(.library(false)) } label: {
          Image(systemName: "magnifyingglass").frame(width: 34, height: 32).contentShape(Rectangle())
        }.accessibilityLabel("일정 검색").help("일정 검색 (⌘F)")
        SettingsGear(action: nav.openSettings).frame(width: 34, height: 32)
      }.buttonStyle(.plain).padding(3).plannerGlass().fixedSize()
    }.padding(.horizontal, 18).padding(.vertical, 10)
  }

  private func tabs(labels: Bool) -> some View {
    HStack(spacing: 2) {
      ForEach(Page.allCases, id: \.self) { page in
        let selected = nav.page == page
        Button {
          if motion.enabled { taps[page, default: 0] &+= 1 }
          nav.page = page
        } label: {
          HStack(spacing: 5) {
            Image(systemName: page.tab.icon)
              .symbolVariant(selected ? .fill : .none)
              .symbolEffect(.bounce, value: taps[page] ?? 0)
              .overlay(alignment: .topTrailing) {
                if page == .focus && store.data.clock != nil {
                  Circle().fill(store.data.clock?.started == nil ? Color.orange : accent)
                    .frame(width: 7, height: 7).offset(x: 4, y: -3)
                }
              }
            if labels { Text(page.tab.title) }
          }.font(.system(size: 13, weight: .medium))
            .foregroundStyle(selected ? accent : Color.primary)
            .padding(.horizontal, 11).frame(height: 32)
            .background {
              if selected {
                Capsule().fill(accent.opacity(0.16))
                  .matchedGeometryEffect(id: labels, in: selection)
              }
            }.contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityLabel(page.tab.title)
          .accessibilityAddTraits(selected ? .isSelected : []).help(page.tab.title)
      }
    }.padding(3).fixedSize().plannerGlass()
      .animation(motion.settle, value: nav.page)
  }
}

// Use the same preference in the main window, detached panels and sheets.
struct PlannerMotion: DynamicProperty {
  @Environment(\.accessibilityReduceMotion) private var reduce
  @AppStorage("plannerMotion") private var requested = true

  static func enabled(requested: Bool, reduce: Bool) -> Bool { requested && !reduce }
  var enabled: Bool { Self.enabled(requested: requested, reduce: reduce) }
  var quick: Animation? { enabled ? .easeOut(duration: 0.16) : nil }
  var settle: Animation? { enabled ? .snappy(duration: 0.26) : nil }
  var reveal: AnyTransition {
    enabled ? .opacity.combined(with: .offset(y: 7)) : .identity
  }
}

// Animate the incoming content only. Keeping a single live page prevents old
// calendars publishing stale hit targets or restarting a timer/scroll view.
enum ArrivalStyle { case horizontal, vertical, fade, immediate }

private struct PageArrival<Value: Comparable>: ViewModifier {
  let value: Value
  let style: ArrivalStyle
  var motion = PlannerMotion()
  @LocalState private var direction: CGFloat = 1
  @LocalState private var sequence = 0

  func body(content: Content) -> some View {
    let horizontalShift: CGFloat = style == .horizontal ? direction * 14 : 0
    let verticalShift: CGFloat = style == .vertical ? 7 : 0
    let enabled = motion.enabled && style != .immediate
    return content.keyframeAnimator(initialValue: CGFloat.zero, trigger: sequence) { view, amount in
      let phase = enabled ? amount : 0
      view.opacity(1 - Double(phase) * 0.38)
        .offset(x: horizontalShift * phase, y: verticalShift * phase)
    } keyframes: { _ in
      LinearKeyframe(CGFloat(1), duration: 0.012)
      CubicKeyframe(CGFloat.zero, duration: 0.20)
    }.onChange(of: value) { old, new in
      guard enabled else { return }
      direction = new > old ? 1 : -1
      sequence &+= 1
    }
  }
}

private struct RollingNumber: ViewModifier {
  let value: Double
  var motion = PlannerMotion()
  func body(content: Content) -> some View {
    content.contentTransition(motion.enabled ? .numericText(value: value) : .identity)
      .animation(motion.quick, value: value)
  }
}

private struct CardHover: ViewModifier {
  @Environment(\.plannerAccent) private var accent
  var motion = PlannerMotion()
  @LocalState private var hovered = false
  func body(content: Content) -> some View {
    let raised = hovered && motion.enabled
    content.overlay {
      RoundedRectangle(cornerRadius: 11).strokeBorder(accent.opacity(raised ? 0.38 : 0))
        .allowsHitTesting(false)
    }
    .shadow(color: .black.opacity(raised ? 0.09 : 0), radius: 4, y: 2)
    .offset(y: raised ? -2 : 0)
    .animation(motion.quick, value: raised)
    .onHover { hovered = $0 }
  }
}

extension View {
  func plannerArrival<Value: Comparable>(_ value: Value, style: ArrivalStyle = .vertical) -> some View {
    modifier(PageArrival(value: value, style: style))
  }

  func rollingNumber(_ value: Double) -> some View { modifier(RollingNumber(value: value)) }
  func cardHover() -> some View { modifier(CardHover()) }
}

// Retain the native progress semantics while interpolating the fill width.
struct PlannerProgress: ProgressViewStyle {
  private struct Fill: View {
    @Environment(\.plannerAccent) private var accent
    let fraction: Double
    var motion = PlannerMotion()
    @LocalState private var appeared = false

    var body: some View {
      Capsule().fill(Color.secondary.opacity(0.14))
        .overlay {
          Capsule().fill(accent)
            .scaleEffect(x: appeared || !motion.enabled ? CGFloat(fraction) : 0, y: 1, anchor: .leading)
        }
        .frame(height: 6)
        .animation(motion.enabled ? .smooth(duration: 0.38) : nil, value: appeared)
        .animation(motion.settle, value: fraction)
        .onAppear { appeared = true }
    }
  }

  func makeBody(configuration: Configuration) -> some View {
    Fill(fraction: min(1, max(0, configuration.fractionCompleted ?? 0)))
  }
}
