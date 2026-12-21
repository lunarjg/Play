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
      self.buttonStyle(.glassProminent).tint(Ink.green)
    } else {
      self.buttonStyle(.borderedProminent).tint(Ink.green)
    }
    #else
    self.buttonStyle(.borderedProminent).tint(Ink.green)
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

struct PlannerToolbar: View {
  @EnvironmentObject private var nav: Navigation
  @EnvironmentObject private var store: Store
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var selection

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
        Button { nav.present(.library(false)) } label: {
          Image(systemName: "magnifyingglass").frame(width: 34, height: 32).contentShape(Rectangle())
        }.accessibilityLabel("일정 검색").help("일정 검색 (⌘F)")
        Button(action: nav.openSettings) {
          Image(systemName: "gearshape").frame(width: 34, height: 32).contentShape(Rectangle())
        }.accessibilityLabel("설정").help("설정 (⌘,)")
      }.buttonStyle(.plain).padding(3).plannerGlass().fixedSize()
    }.padding(.horizontal, 18).padding(.vertical, 10)
  }

  private func tabs(labels: Bool) -> some View {
    HStack(spacing: 2) {
      ForEach(Page.allCases, id: \.self) { page in
        let selected = nav.page == page
        Button {
          nav.page = page
        } label: {
          HStack(spacing: 5) {
            Image(systemName: page.tab.icon)
              .symbolVariant(selected ? .fill : .none)
              .overlay(alignment: .topTrailing) {
                if page == .focus && store.data.clock != nil {
                  Circle().fill(store.data.clock?.started == nil ? Color.orange : Ink.green)
                    .frame(width: 7, height: 7).offset(x: 4, y: -3)
                }
              }
            if labels { Text(page.tab.title) }
          }.font(.system(size: 13, weight: .medium))
            .foregroundStyle(selected ? Ink.green : Color.primary)
            .padding(.horizontal, 11).frame(height: 32)
            .background {
              if selected {
                Capsule().fill(Ink.green.opacity(0.16))
                  .matchedGeometryEffect(id: labels, in: selection)
              }
            }.contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityLabel(page.tab.title)
          .accessibilityAddTraits(selected ? .isSelected : []).help(page.tab.title)
      }
    }.padding(3).fixedSize().plannerGlass()
      .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: nav.page)
  }
}
