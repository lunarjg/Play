import Foundation
import WidgetKit
import OSLog

enum WidgetSharing {
  // Ask WidgetKit to refresh after an upgrade, even for builds without a shared container.
  static func refreshAfterUpgrade() {
    WidgetCenter.shared.getCurrentConfigurations { result in
      let log = Logger(subsystem: "io.github.lunarjg.WinterPlanner.Widget", category: "Lifecycle")
      switch result {
      case .success(let widgets):
        if widgets.contains(where: { $0.kind == "WinterPlannerCalendar" }) {
          log.notice("WP_CONFIGURED")
        } else {
          log.notice("WP_NOT_PLACED")
        }
      case .failure:
        log.notice("WP_CONFIGURATION_QUERY_FAILED")
      }
    }
    guard let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
      UserDefaults.standard.string(forKey: "widgetRefreshBuild") != build else { return }
    WidgetCenter.shared.reloadTimelines(ofKind: "WinterPlannerCalendar")
    UserDefaults.standard.set(build, forKey: "widgetRefreshBuild")
  }

  @MainActor private static var pendingAccent: Task<Void, Never>?

  @MainActor static func flushAccent() {
    guard let pending = pendingAccent else { return }
    pending.cancel()
    pendingAccent = nil
    WidgetCenter.shared.reloadTimelines(ofKind: "WinterPlannerCalendar")
  }

  @MainActor static func publishAccent(_ accent: PlannerAccent) {
    guard let url = PlannerAccent.file, PlannerAccent.read(url) != accent else { return }
    do {
      try Data(accent.hex.utf8).write(to: url, options: .atomic)
      pendingAccent?.cancel()
      pendingAccent = Task {
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        guard !Task.isCancelled else { return }
        pendingAccent = nil
        WidgetCenter.shared.reloadTimelines(ofKind: "WinterPlannerCalendar")
      }
    } catch {
      Logger(subsystem: "io.github.lunarjg.WinterPlanner.Widget", category: "Lifecycle")
        .error("WP_ACCENT_WRITE_FAILED")
    }
  }

  static func publish(_ entries: [Entry]) {
    let log = Logger(subsystem: "io.github.lunarjg.WinterPlanner.Widget", category: "Lifecycle")
    guard let url = WidgetAgenda.file, let calendarURL = WidgetMonth.file else {
      log.error("WP_GROUP_UNAVAILABLE")
      return
    }
    let now = Date()
    let days = (0...1).map { WidgetAgenda.make(entries, on: Dates.add($0, to: now)) }
    do {
      let encoder = JSONEncoder()
      encoder.outputFormatting = .sortedKeys
      let data = try encoder.encode(days)
      let pages = try encoder.encode(WidgetMonth.make(entries, around: now))
      let daysChanged = (try? Data(contentsOf: url)) != data
      let monthChanged = (try? Data(contentsOf: calendarURL)) != pages
      if !daysChanged && !monthChanged {
        log.notice("WP_SNAPSHOT_CURRENT")
        return
      }
      if daysChanged { try data.write(to: url, options: .atomic) }
      if monthChanged { try pages.write(to: calendarURL, options: .atomic) }
      log.notice("WP_SNAPSHOT_WRITTEN")
      WidgetCenter.shared.reloadTimelines(ofKind: "WinterPlannerCalendar")
    } catch {
      log.error("WP_SNAPSHOT_WRITE_FAILED")
    }
  }
}
