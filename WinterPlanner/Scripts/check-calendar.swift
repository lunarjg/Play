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
    rejected = false
    adapter.deleteOccurrence(occurrence) { rejected = $0 != nil }
    try check(rejected, "External deletion rejected without opt-in")
    var next = occurrence
    next.externalID = "synthetic-next"
    var other = occurrence
    other.externalID = "other-calendar"
    adapter.showForChecks([occurrence, next, other])
    adapter.hide(occurrence)
    try check(adapter.events.map(\.externalID) == [next.externalID, other.externalID],
      "Hiding one occurrence preserves another date and another source with the same title")
    try check(adapter.hiddenRows(matching: LibraryQuery("event private")).map(\.id) == ["synthetic"],
      "Hidden search resolves only the hidden occurrence")
    let relaunched = AppleCalendar(defaults: defaults)
    try check(relaunched.hiddenRows(matching: LibraryQuery("private")).isEmpty
      && relaunched.hiddenRows(matching: LibraryQuery("")).first?.date == occurrence.start,
      "Unloaded hidden events retain dates without storing titles")
    relaunched.showForChecks([occurrence, next])
    try check(relaunched.events.count == 1 && relaunched.events.first?.externalID == next.externalID,
      "Hidden occurrence stays hidden on relaunch and reload")
    relaunched.restore("synthetic")
    try check(relaunched.hiddenRows(matching: LibraryQuery("")).isEmpty, "Restored occurrence leaves hidden search")
    try check(relaunched.events.count == 2, "Restore without modifying the source")
    adapter.setLocalHidden(sample.id, true)
    let local = AppleCalendar(defaults: defaults)
    try check(local.visible([sample]).isEmpty && local.hidden.isEmpty, "Local visibility persists independently")
    local.setLocalHidden(sample.id, false)
    try check(local.visible([sample]) == [sample], "Local event restored intact")
    adapter.toggle("synthetic")
    try check(defaults.stringArray(forKey:"appleCalendarIDs") == ["synthetic"],"Calendar source selection persists independently")
    defaults.set(true,forKey:"appleWrite")
    try check(!defaults.bool(forKey: "externalDelete"), "Legacy title editing does not grant deletion")
    rejected = false
    let move = CalendarShift(next, from: next.start, to: Dates.add(1, to:next.start))!
    adapter.move(move) { rejected = $0 != nil }
    try check(rejected && !defaults.bool(forKey: "externalMove"), "Legacy title editing does not grant moves")
    defaults.set(true, forKey: "externalMove")
    defaults.set(true, forKey: "externalDelete")
    adapter.disconnect()
    try check(!defaults.bool(forKey: "externalDelete"), "Disconnect revokes deletion")
    try check(adapter.selected.isEmpty && !defaults.bool(forKey:"appleWrite") && !adapter.connected,"Disconnect clears selected sources and write opt-in")
    try check(!defaults.bool(forKey: "externalMove"), "Disconnect revokes move permission")
    print("Passed 18 calendar checks. No permission request or EventKit write performed.")
  }
}
