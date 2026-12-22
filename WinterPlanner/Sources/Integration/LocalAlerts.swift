import Foundation
import SwiftUI
import UserNotifications

@MainActor final class LocalAlerts: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
  @Published var enabled = UserDefaults.standard.bool(forKey: "localAlerts")
  @Published var status = ""
  private var worker: Task<Void, Never>?
  private var pending: [Entry] = []
  private var dirty = false
  private let center = UNUserNotificationCenter.current()
  private var authorizationGeneration = 0
  func configure(_ value: Bool, store: Store) {
    authorizationGeneration += 1
    let token = authorizationGeneration
    status = ""
    if !value {
      setEnabled(false)
      update(store.data.entries)
      return
    }
    Task {
      do {
        let granted = try await center.requestAuthorization(options: [.alert, .sound])
        guard token == authorizationGeneration else { return }
        setEnabled(granted)
        if !granted {
          status = "Allow notifications in System Settings to receive event reminders."
        }
        update(store.data.entries)
      } catch { if token == authorizationGeneration { status = error.localizedDescription } }
    }
  }
  private func setEnabled(_ value: Bool) {
    enabled = value
    UserDefaults.standard.set(value, forKey: "localAlerts")
  }
  func update(_ entries: [Entry]) {
    pending = entries
    dirty = true
    guard worker == nil else { return }
    worker = Task {
      while dirty {
        dirty = false
        await reconcile(pending)
      }
      worker = nil
    }
  }
  private func reconcile(_ entries: [Entry]) async {
    let existing = await center.pendingNotificationRequests()
    guard !dirty else { return }
    let ids = existing.map(\.identifier).filter { $0.hasPrefix("planner.") }
    guard enabled else {
      if !ids.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ids) }
      return
    }
    var appointments: [(Date, String, String)] = []
    let now = Date()
    let upper = Dates.add(120, to: now)
    for e in entries where e.reminder != nil && [.confirmed, .tentative].contains(e.status) {
      let lead = Double(e.reminder ?? 0) * 60
      for o in Layout.occurrences(e, from: Dates.local.startOfDay(for: now), to: upper.addingTimeInterval(lead)) {
        let date = o.start.addingTimeInterval(-lead)
        if date > now && date < upper { appointments.append((date, "planner." + o.id, e.title)) }
      }
    }
    let upcoming = appointments.sorted { $0.0 < $1.0 }.prefix(60)
    let keep = Set(upcoming.map { $0.1 })
    center.removePendingNotificationRequests(withIdentifiers: ids.filter { !keep.contains($0) })
    for (date, id, title) in upcoming {
      guard enabled, !dirty else { return }
      let content = UNMutableNotificationContent()
      content.title = title
      content.sound = .default
      var parts = Dates.local.dateComponents(
        [.year, .month, .day, .hour, .minute, .second], from: date)
      parts.timeZone = .current
      let request = UNNotificationRequest(
        identifier: id, content: content,
        trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
      do { try await center.add(request) } catch {
        status = error.localizedDescription
        break
      }
    }
  }
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .sound] }
  func install() {
    center.delegate = self
    if !enabled { update([]) }
  }
}
struct AlertSettings: View {
  @EnvironmentObject var alerts: LocalAlerts
  @EnvironmentObject var store: Store
  var body: some View {
    Toggle(
      "Deliver event reminders",
      isOn: Binding(
        get: { alerts.enabled }, set: { alerts.configure($0, store: store) }))
    if !alerts.status.isEmpty { Text(alerts.status).font(.caption) }
  }
}
