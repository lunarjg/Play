import Foundation

@main struct CoreChecks {
  static func main() throws {
    let zone = TimeZone(identifier: "America/New_York")!
    let c = Dates.calendar(zone)
    func d(_ y: Int, _ m: Int, _ n: Int) -> Date { Dates.day(y, m, n, in: c) }
    var count = 0
    func check(_ condition: @autoclosure () throws -> Bool, _ title: String) throws {
      guard try condition() else { throw PlannerError("FAILED: " + title) }
      count += 1
      print("PASS  " + title)
    }
    func rejects(_ body: () throws -> Void) -> Bool {
      do {
        try body()
        return false
      } catch { return true }
    }
    try check(Dates.weeks(d(2024, 2, 1), weekly: false, in: c).count == 5, "Leap February grid")
    try check(Dates.weeks(d(2021, 2, 1), weekly: false, in: c).count == 4, "Four-week February")
    try check(Dates.weeks(d(2026, 8, 15), weekly: false, in: c).count == 6, "Six-week August")
    try check(Dates.week(d(2027, 1, 1), in: c) == d(2026, 12, 28), "Monday start across New Year")
    var e = Entry()
    e.title = "연구"
    e.start = d(2027, 1, 31)
    e.end = e.start
    e.zone = zone.identifier
    e.frequency = .monthly
    let month = Layout.occurrences(e, from: d(2027, 2, 1), to: d(2027, 4, 1), in: c)
    try check(month.count == 1 && month[0].start == d(2027, 3, 31), "Monthly 31st skips February")
    e.start = d(2024, 2, 29)
    e.end = e.start
    e.frequency = .yearly
    try check(
      Layout.occurrences(e, from: d(2025, 1, 1), to: d(2029, 1, 1), in: c).map(\.start) == [
        d(2028, 2, 29)
      ], "Leap-day yearly recurrence")
    e.start = c.date(bySettingHour: 9, minute: 0, second: 0, of: d(2027, 3, 7))
    e.end = e.start!.addingTimeInterval(3600)
    e.frequency = .weekly
    e.allDay = false
    let timed = Layout.occurrences(e, from: d(2027, 3, 7), to: d(2027, 3, 22), in: c)
    try check(
      timed.count == 3
        && timed.allSatisfy {
          c.component(.hour, from: $0.start) == 9 && $0.end.timeIntervalSince($0.start) == 3600
        }, "Weekly wall time and duration across DST")
    e.repeatUntil = d(2027, 3, 14)
    try check(
      Layout.occurrences(e, from: d(2027, 3, 7), to: d(2027, 3, 22), in: c).count == 2,
      "Inclusive repeat end")
    e.repeatUntil = nil
    e.frequency = .none
    e.allDay = true
    e.start = d(2026, 12, 30)
    e.end = d(2027, 1, 6)
    let items = Layout.occurrences(e, from: d(2026, 12, 28), to: d(2027, 1, 11), in: c)
    let lanes = Layout.lanes(items, week: d(2026, 12, 28), in: c)
    let next = Layout.lanes(items, week: d(2027, 1, 4), in: c)
    try check(
      lanes.first?.column == 2 && lanes.first?.length == 5 && next.first?.length == 3,
      "Continuous multiday bars split at week/year boundary")
    var other = e
    other.id = UUID()
    let mixed = items + Layout.occurrences(other, from: d(2026, 12, 28), to: d(2027, 1, 11), in: c)
    try check(
      Set(Layout.lanes(mixed, week: d(2026, 12, 28), in: c).map(\.lane)).count == 2,
      "Overlapping spans occupy separate lanes")
    let tokyo = Dates.calendar(TimeZone(identifier: "Asia/Tokyo")!)
    let abroad = Layout.occurrences(
      e, from: Dates.day(2026, 12, 28, in: tokyo), to: Dates.day(2027, 1, 11, in: tokyo), in: tokyo)
    try check(
      abroad.first?.start == Dates.day(2026, 12, 30, in: tokyo),
      "All-day civil date preserved when traveling")
    e.allDay = false
    e.start = d(2027, 1, 1).addingTimeInterval(-3600)
    e.end = d(2027, 1, 1)
    try check(
      Layout.occurrences(e, from: d(2027, 1, 1), to: d(2027, 1, 2), in: c).isEmpty,
      "Timed midnight end is exclusive")
    var plan = Entry()
    plan.title = "Trip"
    plan.status = .unscheduled
    Layout.move(&plan, from: nil, to: d(2027, 2, 10), in: c)
    try check(
      plan.status == .tentative && plan.start != nil, "Scheduling a plan preserves uncertainty")
    var a = Archive()
    Winter.load(&a)
    let seeded = a
    Winter.load(&a)
    try check(
      a == seeded && a.entries.filter { $0.status == .unscheduled }.count == 4,
      "Optional winter seed is idempotent and undated plans stay unscheduled")
    try check(
      Dates.days(Winter.date(12, 21), Winter.date(2, 28), in: Winter.cal) + 1 == 70
        && a.projects.map(\.weekly).reduce(0, +) == 34, "70 days and 34 proposed weekly hours")
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let s = Store(folder: tmp)
    try check(s.change { $0 = a }, "Commit seed to isolated store")
    try check(Store(folder: tmp).data == a, "Atomic JSON round trip")
    let bad = Data("{\"version\":99}".utf8)
    try check(rejects { _ = try Files.decode(bad) }, "Reject future schema")
    var invalid = a
    invalid.entries.append(a.entries[0])
    try check(rejects { _ = try Files.encode(invalid) }, "Reject duplicate identifiers")
    invalid = a
    invalid.entries[0].projectID = UUID()
    try check(rejects { _ = try Files.encode(invalid) }, "Reject dangling references")
    var legacy = a
    legacy.version = 1
    legacy.palette = nil
    try check(
      try Files.decode(JSONEncoder().encode(legacy)).version == 3,
      "Migrate version 1 without palette")
    _ = s.save(plan)
    try Data("broken".utf8).write(to: s.primary)
    let broken = Store(folder: tmp)
    try check(broken.blocked && !broken.save(plan), "Damaged store is write-protected")
    try broken.restore(broken.backup)
    try check(broken.data == a && !broken.blocked, "Restore previous snapshot")
    let malformed = tmp.appendingPathComponent("bad.json")
    try bad.write(to: malformed)
    try check(
      rejects { try broken.restore(malformed) } && broken.data == a,
      "Invalid import leaves current data intact")
    var clock = Archive()
    clock.clock = ClockState(started: d(2027, 3, 14))
    Store.flushClock(&clock, now: d(2027, 3, 15).addingTimeInterval(3600), in: c)
    try check(
      clock.logs.map(\.seconds) == [23 * 3600, 3600] && clock.clock?.started == nil,
      "Focus accounting splits local days across DST")
    // Use the already recovered writer to verify a paused clock survives a fresh load.
    broken.start(project: nil, entry: nil)
    broken.pauseResume()
    try check(
      Store(folder: tmp).data.clock != nil && Store(folder: tmp).data.clock?.started == nil,
      "Paused clock survives restart")
    try check(
      Achievement(a).total == 0, "Winter seed awards zero XP for previously studied chapters")
    var demo = a
    let jones = demo.projects.first { $0.title == "Jones Polynomial" }!
    let day = d(2027, 1, 12)
    demo.logs = [WorkLog(date: day, seconds: 5400, projectID: jones.id)]
    var goal = Goal()
    goal.title = "Research 3 hours"
    goal.start = day
    goal.due = day
    goal.projectID = jones.id
    try check(
      goal.progress(demo, now: day, in: c).current == 1.5 && Achievement(demo).focus == 18,
      "90 minutes of Jones research gives 50% of a 3 h goal and 18 XP")
    demo.goals = [goal]
    var another = goal
    another.id = UUID()
    demo.goals?.append(another)
    try check(Achievement(demo).total == 18, "Overlapping goals share the same underlying XP")
    demo.logs.append(WorkLog(date: day, seconds: 5400, projectID: jones.id))
    try check(
      goal.progress(demo, now: day, in: c).current == 3 && Achievement(demo).total == 36,
      "Completing the 3 h goal yields exactly 36 XP")
    demo.logs.append(
      WorkLog(date: Dates.add(1, to: day, in: c), seconds: 3600, projectID: jones.id))
    demo.logs.append(WorkLog(date: day, seconds: 3600, projectID: nil))
    try check(
      goal.progress(demo, now: day, in: c).current == 3,
      "Goals ignore other projects and out-of-period sessions")
    demo.clock = ClockState(projectID: jones.id, started: day)
    try check(
      goal.progress(demo, now: day.addingTimeInterval(1800), in: c).current == 3.5
        && Achievement(demo).focus == 60,
      "Active time contributes to goal progress; XP is banked on pause or stop")
    demo.clock = nil
    var step = Entry()
    step.title = "Draft slides"
    step.status = .completed
    demo.entries.append(step)
    var tasks = Goal()
    tasks.title = "Talk"
    tasks.metric = .checklist
    tasks.steps = [step.id]
    demo.goals?.append(tasks)
    try check(
      try Files.decode(Files.encode(demo)) == demo && tasks.progress(demo).current == 1
        && Achievement(demo).tasks == 10,
      "Undated completed checklist item round-trips and earns 10 XP")
    demo.entries[demo.entries.count - 1].status = .unscheduled
    try check(
      Achievement(demo).tasks == 0 && tasks.progress(demo).current == 0,
      "Unchecking reverses progress without duplicate XP")
    let book = demo.projects.firstIndex { $0.title == "Characteristic Classes" }!
    demo.projects[book].done = Set(1...11)
    try check(
      Achievement(demo).chapters == 125 && Achievement(demo).milestones == 50,
      "Chapters 7–11 earn 125 XP plus the 50 XP target bonus")
    var levels = Archive()
    for (xp, lvl) in [(0, 1), (99, 1), (100, 2), (249, 2), (250, 3), (450, 4)] {
      levels.logs = [WorkLog(seconds: Double(xp) * 300)]
      try check(Achievement(levels).level == lvl, "Level boundary at \(xp) XP")
    }
    let huge = tmp.appendingPathComponent("oversized.json")
    try Data(repeating: 0, count: Files.limit + 1).write(to: huge)
    try check(rejects { _ = try Files.read(huge) }, "Oversized import rejected before decoding")
    let oversizedPrimary = tmp.appendingPathComponent("oversized-store")
    let oversizedStore = Store(folder: oversizedPrimary)
    try FileManager.default.copyItem(at: huge, to: oversizedStore.primary)
    let protected = Store(folder: oversizedPrimary)
    try protected.restore(broken.primary)
    try check(
      !protected.blocked && protected.data == broken.data,
      "Recover oversized damaged primary from a valid backup")
    var oldV2 = demo
    oldV2.goals = nil
    oldV2.version = 2
    let migrated = try Files.decode(JSONEncoder().encode(oldV2))
    try check(
      migrated.version == 3 && migrated.goals == [] && migrated.logs == demo.logs,
      "Migrate v2 to goals schema with intact time records")
    try check(broken.change { $0 = demo }, "Persist goal references")
    broken.delete(step.id)
    try check(
      broken.data.goals?.last?.steps.isEmpty == true,
      "Deleting a linked event cleans checklist references")
    var dense = Archive()
    var long = Entry()
    long.title = "Long daily series"
    long.frequency = .daily
    long.start = d(2027, 1, 1)
    long.end = d(2036, 1, 1)
    for _ in 0..<12 {
      long.id = UUID()
      dense.entries.append(long)
    }
    try check(
      rejects { _ = try Files.encode(dense) }, "Reject archives with excessive recurrence expansion"
    )
    var shifted = Entry()
    shifted.title = "Weekly seminar"
    shifted.allDay = false
    shifted.frequency = .weekly
    shifted.zone = zone.identifier
    shifted.start = c.date(bySettingHour: 10, minute: 0, second: 0, of: d(2027, 3, 7))
    shifted.end = shifted.start!.addingTimeInterval(5400)
    shifted.repeatUntil = d(2027, 4, 4)
    Layout.move(&shifted, from: d(2027, 3, 14), to: d(2027, 3, 16), in: c)
    try check(
      c.component(.hour, from: shifted.start!) == 10 && c.component(.day, from: shifted.start!) == 9
        && shifted.end!.timeIntervalSince(shifted.start!) == 5400
        && shifted.repeatUntil == d(2027, 4, 6),
      "Moving an occurrence shifts the series and cutoff while retaining wall time")
    let result = Layout.occurrences(
      shifted, from: Dates.day(2027, 3, 1, in: tokyo), to: Dates.day(2027, 4, 1, in: tokyo),
      in: tokyo)
    try check(
      result.first?.start == shifted.start && result.count == 4,
      "Timed events preserve their absolute instants in another time zone")
    var restarted = Archive()
    restarted.clock = ClockState(projectID: nil, entryID: nil, started: day, elapsed: 300)
    try check(
      broken.change { $0 = restarted } && Store(folder: tmp).data.clock == restarted.clock,
      "Running timer restores its anchor and prior elapsed time")
    Store.flushClock(&restarted, now: day.addingTimeInterval(600), in: c)
    try check(
      restarted.clock?.elapsed == 900 && restarted.logs.map(\.seconds) == [600],
      "Resume appends only the new interval")
    let exporter = tmp.appendingPathComponent("exported.json")
    try broken.export(exporter)
    let destination = Store(folder: tmp.appendingPathComponent("fresh"))
    try destination.restore(exporter)
    try check(
      destination.data == broken.data && Store(folder: destination.folder).data == broken.data,
      "Export and import into another store survive relaunch")
    var invalidGoal = demo
    invalidGoal.goals?[0].steps.insert(UUID())
    try check(rejects { _ = try Files.encode(invalidGoal) }, "Reject orphaned checklist references")
    var badZone = demo
    badZone.entries[0].zone = "Not/AZone"
    try check(rejects { _ = try Files.encode(badZone) }, "Unknown time zone rejected atomically")
    let duplicateDaily = mixed + mixed
    let packed = Layout.lanes(duplicateDaily, week: d(2026, 12, 28), in: c)
    try check(packed.map(\.lane) == [0, 1, 2, 3], "Dense overlapping spans do not share a lane")
    var phoneData = demo
    phoneData.projects[0].notes = "research-private-test"
    phoneData.phone = PhoneHistory()
    let pair = phoneData.phone!.pair
    let add = PhoneOperation(id: UUID(), action: "add", title: "연구 계획", category: .research)
    let timedLog = PhoneOperation(id: UUID(), action: "focus", project: demo.projects[0].id, seconds: 1500, time: 1_800_000_000)
    let complete = PhoneOperation(id: UUID(), action: "complete", item: add.id, before: .unscheduled)
    let edits = PhoneQueue(pair: pair, operations: [add, complete, timedLog])
    try PhoneLink.merge(edits, into: &phoneData)
    try check(phoneData.entries.last?.status == .completed && phoneData.entries.last?.start == nil, "Phone creates and completes an undated Korean plan")
    try check(Achievement(phoneData).total == Achievement(demo).total + 15, "Phone focus and completion use the Mac XP formula")
    let once = phoneData
    phoneData = try Files.decode(Files.encode(phoneData))
    try PhoneLink.merge(edits, into: &phoneData)
    try check(phoneData == once, "Receipts survive disk reload and replay without duplicate XP")
    var foreign = edits
    foreign = PhoneQueue(pair: UUID(), operations: edits.operations)
    try check(rejects { try PhoneLink.merge(foreign, into: &phoneData) } && phoneData == once, "Reject another planner's edits atomically")
    let reopen = PhoneOperation(id: UUID(), action: "reopen", item: add.id, before: .completed)
    try PhoneLink.merge(PhoneQueue(pair: pair, operations: [reopen]), into: &phoneData)
    try check(phoneData.entries.last?.status == .unscheduled, "Reopening preserves unscheduled status")
    let stale = PhoneOperation(id: UUID(), action: "complete", item: add.id, before: .confirmed)
    let badDate = PhoneOperation(id: UUID(), action: "add", title: "Invalid", day: "2027-02-29", zone: zone.identifier)
    let good = PhoneOperation(id: UUID(), action: "add", title: "Leap", day: "2028-02-29", zone: "Asia/Seoul")
    try PhoneLink.merge(PhoneQueue(pair: pair, operations: [stale, badDate, good]), into: &phoneData)
    try check(phoneData.phone?.receipts[stale.id.uuidString]?.isEmpty == false && phoneData.entries.first(where: { $0.id == add.id })?.status == .unscheduled, "Conflicting desktop status is preserved and reported")
    try check(phoneData.phone?.receipts[badDate.id.uuidString]?.isEmpty == false && phoneData.entries.last?.title == "Leap", "Invalid day isolated from valid adjacent command")
    let mobileBook = phoneData.projects.first { $0.kind == .study && $0.tracksChapters != false && $0.baseline < $0.target }!
    let mobileIndex = phoneData.projects.firstIndex(where: { $0.id == mobileBook.id })!
    phoneData.projects[mobileIndex].done.remove(mobileBook.baseline + 1)
    let chapter = PhoneOperation(id:UUID(), action:"chapter", project:mobileBook.id, chapter:mobileBook.baseline + 1, marked:true)
    let phoneGoal = PhoneOperation(id:UUID(), action:"goal", title:"연구 세 시간", project:mobileBook.id, time:1_800_000_000, hours:3)
    try PhoneLink.merge(PhoneQueue(pair:pair,operations:[phoneGoal,chapter,chapter]),into:&phoneData)
    try check(phoneData.goals?.last?.hours == 3 && phoneData.goals?.last?.projectID == mobileBook.id, "Phone creates a project focus goal")
    try check(phoneData.projects.first(where: { $0.id == mobileBook.id })!.done.contains(mobileBook.baseline + 1), "Phone chapter completion updates the Mac book")
    let output = try PhoneLink.snapshot(phoneData, now: d(2027,1,15))
    let projection = try JSONSerialization.jsonObject(with: output) as! [String:Any]
    try check(projection["pair"] as? String == pair.uuidString && projection["xp"] as? Int == Achievement(phoneData).total && projection["logs"] == nil && projection["clock"] == nil, "Projection contains receipts and XP and excludes raw focus history")
    let dataText = String(decoding: output, as: UTF8.self)
    try check(!dataText.contains("research-private-test"), "Private research notes excluded from snapshot")
    if let path = ProcessInfo.processInfo.environment["PLANNER_MOBILE_FIXTURE"] {
      try output.write(to: URL(fileURLWithPath:path))
    }
    print("Passed \(count) checks.")
    if CommandLine.arguments.contains("--benchmark") { try benchmark() }
  }
  static func benchmark() throws {
    let c = Dates.calendar(TimeZone(identifier: "Asia/Seoul")!)
    let first = Dates.day(2026, 1, 1, in: c)
    var a = Archive()
    for i in 0..<1200 {
      var e = Entry()
      e.title = "Study session \(i)"
      e.zone = c.timeZone.identifier
      e.start = Dates.add(i % 365, to: first, in: c)
      e.end = Dates.add(i % 3, to: e.start!, in: c)
      e.frequency = i % 10 == 0 ? .weekly : .none
      a.entries.append(e)
    }
    try Files.validate(a)
    var counts = 0
    var results: [Double] = []
    for i in 0..<36 {
      let month = c.date(byAdding: .month, value: i, to: first)!
      let weeks = Dates.weeks(month, weekly: false, in: c)
      let before = ProcessInfo.processInfo.systemUptime
      let visible = a.entries.flatMap {
        Layout.occurrences($0, from: weeks[0], to: Dates.add(7, to: weeks.last!, in: c), in: c)
      }
      for w in weeks { counts += Layout.lanes(visible, week: w, in: c).count }
      results.append((ProcessInfo.processInfo.systemUptime - before) * 1000)
    }
    results.sort()
    print(
      String(
        format:
          "Benchmark: 1,200 entries including 120 weekly series, 36 months, %d spans. Median %.1f ms, p95 %.1f ms per full month layout.",
        counts, results[results.count / 2], results[33]))
  }
}
