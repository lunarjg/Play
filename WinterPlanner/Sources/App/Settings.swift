import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @Environment(\.dismiss) var dismiss
  @AppStorage("opacity") var opacity = 0.98
  @AppStorage("textSize") var font = 13.0
  @AppStorage("maxRows") var rows = 4
  @AppStorage("desktop") var desktop = false
  @AppStorage("pass") var pass = false
  @LocalState private var restoreURL: URL?
  @LocalState private var info = ""
  @LocalState private var tab = 0
  @LocalState private var login = SMAppService.mainApp.status == .enabled
  var body: some View {
    VStack {
      HStack {
        sectionTitle("Settings")
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding()
      Picker("Section", selection: $tab) {
        Text("General").tag(0)
        Text("Data").tag(1)
        Text("Integrations").tag(2)
        Text("Android").tag(3)
      }.pickerStyle(.segmented).labelsHidden().padding(.horizontal)
      Form {
        if tab == 0 {
          Toggle("Desktop mode", isOn: $desktop)
          Toggle("Click through in desktop mode", isOn: $pass)
          Text("To edit again, click Winter Planner in the Dock or choose Interactive Mode in the menu bar.").font(.caption)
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
          Button("Export JSON backup…", action: export)
          Button("Import JSON…", action: chooseImport)
          Button("Restore previous save…") { restoreURL = store.backup }
        } else if tab == 3 {
          MobileSettings()
        } else {
          AlertSettings()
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
      }.formStyle(.grouped)
      if !info.isEmpty { Text(info).font(.callout).padding(8) }
    }.frame(width: 520, height: 520)
      .confirmationDialog(
        "Replace all planner data with this backup?",
        isPresented: Binding(get: { restoreURL != nil }, set: { if !$0 { restoreURL = nil } })
      ) {
        Button("Restore backup", role: .destructive) {
          guard let url = restoreURL else { return }
          do {
            try store.restore(url)
            info = "Backup restored."
          } catch { info = error.localizedDescription }
          restoreURL = nil
        }
      }
  }
  func export() {
    let p = NSSavePanel()
    p.allowedContentTypes = [.json]
    p.nameFieldStringValue = "WinterPlanner-backup.json"
    if p.runModal() == .OK, let url = p.url {
      do {
        try store.export(url)
        info = "Backup exported."
      } catch { info = error.localizedDescription }
    }
  }
  func chooseImport() {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.json]
    if p.runModal() == .OK { restoreURL = p.url }
  }
}
