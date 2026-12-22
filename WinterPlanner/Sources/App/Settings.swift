import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

// The Settings window has a fixed content width. Keep all six segments the
// same size even when a new release becomes available or the form reflows.
struct SettingsTabs: NSViewRepresentable {
  static let sections = [(0, "일반"), (5, "기간"), (1, "데이터"), (2, "연동"), (3, "Android"), (4, "업데이트")]
  @Binding var selection: Int
  let available: Bool

  @MainActor final class Coordinator: NSObject {
    let selection: Binding<Int>
    init(_ selection: Binding<Int>) { self.selection = selection }
    @objc func selectTab(_ sender: NSSegmentedControl) {
      guard SettingsTabs.sections.indices.contains(sender.selectedSegment) else { return }
      selection.wrappedValue = SettingsTabs.sections[sender.selectedSegment].0
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator($selection) }

  func makeNSView(context: Context) -> NSSegmentedControl {
    let control = NSSegmentedControl(labels: Self.sections.map { $0.1 }, trackingMode: .selectOne,
      target: context.coordinator, action: #selector(Coordinator.selectTab(_:)))
    control.segmentDistribution = .fillEqually
    control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    control.setAccessibilityLabel("설정 항목")
    return control
  }

  func updateNSView(_ control: NSSegmentedControl, context: Context) {
    control.selectedSegment = Self.sections.firstIndex { $0.0 == selection } ?? 0
    control.setToolTip(available ? "새 업데이트가 있습니다" : "업데이트", forSegment: Self.sections.count - 1)
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
    CGSize(width: proposal.width ?? 480, height: nsView.intrinsicContentSize.height)
  }
}

struct SettingsView: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @ObservedObject var updater: SoftwareUpdate
  let hostWindow: () -> NSWindow?
  let closeWindow: () -> Void
  @AppStorage("plannerMotion") private var motion = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage("opacity") var opacity = 0.98
  @AppStorage("textSize") var font = 13.0
  @AppStorage("maxRows") var rows = 4
  @AppStorage("desktop") var desktop = false
  @AppStorage("monthMode") var monthMode = "follow"
  @AppStorage("monthPass") var monthPass = false
  @AppStorage("monthLocked") var monthLocked = false
  @AppStorage("monthBorderless") var monthBorderless = false
  @AppStorage("monthOpacity") var monthOpacity = 1.0
  @AppStorage("pass") var pass = false
  @LocalState private var restoreURL: URL?
  @LocalState private var info = ""
  private var tab: Int { updater.settingsTab }
  @LocalState private var login = SMAppService.mainApp.status == .enabled
  var body: some View {
    VStack {
      HStack {
        sectionTitle("설정")
        if updater.available {
          Button("새 버전 ↑") { updater.settingsTab = 4 }.controlSize(.small)
        }
        Spacer()
        Button("완료", action: closeWindow).keyboardShortcut(.cancelAction)
      }.padding()
      SettingsTabs(selection: $updater.settingsTab, available: updater.available)
        .frame(width: 480)
      Form {
        if tab == 0 {
          AccentSettings()
          Toggle("애니메이션 효과", isOn: $motion)
          if reduceMotion { Text("macOS 동작 줄이기가 켜져 있어 애니메이션을 생략합니다.").font(.caption) }
          Toggle("Desktop mode", isOn: $desktop)
          Toggle("Click through in desktop mode", isOn: $pass)
          Text("고정한 달력에서 날짜와 일정을 클릭하려면 클릭 통과를 끄세요.").font(.caption)
          Picker("큰 월간 달력", selection: $monthMode) {
            Text("메인 창과 함께").tag("follow")
            Text("바탕화면 고정").tag("pinned")
            Text("일반 창").tag("normal")
          }
          if monthMode == "pinned" { Toggle("큰 달력 클릭 통과", isOn: $monthPass) }
          Toggle("큰 달력 위치와 크기 잠금", isOn: $monthLocked)
          Toggle("큰 달력 제목 막대 숨기기", isOn: $monthBorderless)
          Slider(value: $monthOpacity, in: 0.35...1) { Text("큰 달력 배경 불투명도") }
          Slider(value: $opacity, in: 0.35...1) { Text("Background opacity") }
          Slider(value: $font, in: 12...19, step: 1) { Text("Calendar type · \(Int(font)) pt") }
          Stepper("Rows per day · \(rows)", value: $rows, in: 1...12)
          ForEach(Category.allCases) { k in
            ColorPicker(
              k.rawValue,
              selection: Binding(
                get: { Color(hex: store.data.palette?[k.rawValue] ?? k.hex) },
                set: { v in
                  store.change {
                    $0.palette = ($0.palette ?? [:]).merging([k.rawValue: rgb(v)]) { _, new in new }
                  }
                }), supportsOpacity: false)
          }
        } else if tab == 5 {
          PeriodSettings()
        } else if tab == 1 {
          Button(store.data.winterLoaded ? "Winter 2026–27 loaded" : "Load Winter 2026–27 plan") {
            if store.change(Winter.load) {
              nav.date = Winter.date(12, 21)
              info = "Winter plan loaded."
            }
          }.disabled(store.data.winterLoaded || store.blocked)
          Text(
            "Adds the break, deadlines, tentative goals, study groups and research projects. Your existing items are kept."
          ).font(.caption)
          Section("Winter Planner · " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")) {
            Link("GitHub에서 최신 버전 확인", destination: URL(string:
              "https://github.com/lunarjg/Play/tree/winter-planner-standalone/WinterPlanner")!)
            Link("독립 브랜치 소스 ZIP 다운로드", destination: URL(string:
              "https://github.com/lunarjg/Play/archive/refs/heads/winter-planner-standalone.zip")!)
            Text("GitHub 로그인 후 WinterPlanner 폴더의 Build Winter Planner.command를 실행하세요.").font(.caption)
          }
          Button("Export JSON backup…", action: export)
          Button("Import JSON…", action: chooseImport)
          Button("Restore previous save…") { restoreURL = store.backup }
        } else if tab == 4 {
          UpdateSettings(updater: updater)
        } else if tab == 3 {
          MobileSettings(hostWindow: hostWindow)
        } else {
          AlertSettings()
          ImportSettings(hostWindow: hostWindow)
          AppleSettings()
          ReminderSettings()
          Toggle(
            "Launch at login",
            isOn: Binding(
              get: { login },
              set: { value in
                do {
                  if value {
                    try SMAppService.mainApp.register()
                  } else {
                    try SMAppService.mainApp.unregister()
                  }
                  login = SMAppService.mainApp.status == .enabled
                  if SMAppService.mainApp.status == .requiresApproval {
                    info = "Enable Winter Planner in System Settings → Login Items."
                  }
                } catch { info = error.localizedDescription }
              }))
        }
      }.formStyle(.grouped).frame(width: 520)
      if !info.isEmpty && (tab == 1 || tab == 2) {
        Text(info).font(.callout).lineLimit(3).help(info).frame(width: 480).padding(.vertical, 8)
      }
    }.frame(width: 520, height: 520)
      .confirmationDialog(
        "백업으로 교체할까요? 같은 기기의 백업에 빠진 모바일 변경은 가능한 경우 다시 적용됩니다.",
        isPresented: Binding(get: { restoreURL != nil }, set: { if !$0 { restoreURL = nil } }),
        titleVisibility: .visible, presenting: restoreURL
      ) { url in
        Button("백업 복원", role: .destructive) {
          do {
            try store.restore(url)
            info = "Backup restored."
          } catch { info = error.localizedDescription }
          restoreURL = nil
        }
      } message: { url in
        Text(url.lastPathComponent + (store.data.clock == nil ? "" :
          "\n진행 중인 Focus도 백업 상태로 교체됩니다. 현재 기록을 유지하려면 취소하고 먼저 종료 및 저장하세요."))
      }
  }
  func export() {
    let p = NSSavePanel()
    p.allowedContentTypes = [.json]
    p.nameFieldStringValue = "WinterPlanner-backup.json"
    guard let host = hostWindow() else { return }
    p.beginSheetModal(for: host) { response in
      guard response == .OK, let url = p.url else { return }
      do {
        try store.export(url)
        info = "Backup exported."
      } catch { info = error.localizedDescription }
    }
  }
  func chooseImport() {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.json]
    guard let host = hostWindow() else { return }
    p.beginSheetModal(for: host) { response in
      if response == .OK { restoreURL = p.url }
    }
  }
}

private struct AccentSettings: View {
  @AppStorage(PlannerAccent.key) private var selection = PlannerAccent.original
  @Environment(\.colorScheme) private var scheme
  @Environment(\.plannerAccent) private var accent
  private func choose(_ hex: String) {
    let theme = PlannerAccent(hex)
    selection = theme.hex
    WidgetSharing.publishAccent(theme)
  }

  private let presets = [
    ("포레스트", PlannerAccent.original), ("블루", "007AFF"), ("인디고", "5856D6"),
    ("퍼플", "AF52DE"), ("로즈", "FF2D55"), ("오렌지", "FF9500"),
    ("청록", "0097A7"), ("그래파이트", "66666D")
  ]

  var body: some View {
    Section("테마 색상") {
      HStack(spacing: 9) {
        ForEach(presets, id: \.1) { name, hex in
          let selected = selection == hex
          Button { choose(hex) } label: {
            Circle().fill(PlannerAccent(hex).display(scheme)).frame(width: 24, height: 24)
              .overlay {
                if selected {
                  Image(systemName: "checkmark").font(.caption.bold())
                    .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                }
              }
              .padding(3)
              .overlay { Circle().strokeBorder(selected ? accent : .clear, lineWidth: 1.5) }
              .contentShape(Circle())
          }.buttonStyle(.plain).help(name).accessibilityLabel(name)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      HStack {
        ColorPicker("직접 선택", selection: Binding(
          get: { Color(hex: selection) }, set: { choose(rgb($0)) }), supportsOpacity: false)
        Spacer()
        Button("기본색으로 복원") { choose(PlannerAccent.original) }
          .disabled(selection == PlannerAccent.original)
      }
      Text("라이트·다크 모드에 맞춰 밝기를 조절합니다. 일정별 색상은 유지됩니다.")
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}
