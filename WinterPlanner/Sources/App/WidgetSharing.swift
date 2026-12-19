import Foundation
import WidgetKit

enum WidgetSharing {
  // Ask WidgetKit to refresh after an upgrade, even for builds without a shared container.
  static func refreshAfterUpgrade() {
    guard let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
      UserDefaults.standard.string(forKey: "widgetRefreshBuild") != build else { return }
    WidgetCenter.shared.reloadTimelines(ofKind: "WinterPlannerCalendar")
    UserDefaults.standard.set(build, forKey: "widgetRefreshBuild")
  }

  static func publish(_ entries: [Entry]) {
    guard let url = WidgetAgenda.file else { return }
    let now = Date()
    let days = (0...1).map { WidgetAgenda.make(entries, on: Dates.add($0, to: now)) }
    do {
      let data = try JSONEncoder().encode(days)
      if (try? Data(contentsOf: url)) == data { return }
      try data.write(to: url, options: .atomic)
      WidgetCenter.shared.reloadTimelines(ofKind: "WinterPlannerCalendar")
    } catch {
      NSLog("Winter Planner could not update the widget snapshot.")
    }
  }
}
