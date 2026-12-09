import Foundation
import EventKit

// Exercises the integration's closed gates without asking for access or touching a real event.
@main struct CalendarChecks {
  @MainActor static func main() throws {
    let name = "io.github.lunarjg.WinterPlanner.test." + UUID().uuidString
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName:name) }
    let adapter = AppleCalendar(defaults:defaults)
    func check(_ condition:Bool,_ title:String) throws {
      guard condition else {throw PlannerError("FAILED: " + title)}
      print("PASS  " + title)
    }
    try check(!adapter.connected && !defaults.bool(forKey:"appleWrite"),"Fresh settings default to disconnected and read-only")
    adapter.show(Date(),weekly:false)
    try check(adapter.events.isEmpty && adapter.sources.isEmpty,"Browsing an offline month does not access calendars")
    var sample = Entry()
    sample.title = "Private synthetic event"
    let occurrence = Occurrence(item:sample,start:Date(),end:Date(),externalID:"synthetic")
    var rejected = false
    adapter.rename(occurrence,title:"Edited",notes:""){rejected = $0 != nil}
    try check(rejected,"External edit rejected without opt-in")
    adapter.toggle("synthetic")
    try check(defaults.stringArray(forKey:"appleCalendarIDs") == ["synthetic"],"Calendar source selection persists independently")
    defaults.set(true,forKey:"appleWrite")
    adapter.disconnect()
    try check(adapter.selected.isEmpty && !defaults.bool(forKey:"appleWrite") && !adapter.connected,"Disconnect clears selected sources and write opt-in")
    print("Passed 5 calendar gate checks. No permission request or EventKit write performed.")
  }
}
