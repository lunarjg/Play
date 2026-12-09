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
    // Textbook catalog, per-chapter XP and backward compatibility (1.2).
    let synthetic = """
      {"version":2,"xpRule":"test","categories":[
       {"key":"alg-top","ko":"대수적 위상수학","en":"Algebraic Topology"},
       {"key":"linear-algebra","ko":"선형대수","en":"Linear Algebra"}],
      "books":[
       {"id":"synth-top","title":"Synthetic Topology Notes","author":"Tester","edition":"1판",
        "categories":["alg-top"],"scope":"","status":"","notes":"","source":"","totalXP":210,"stages":[
        {"n":5,"label":"5","title":"Characteristic Classes","xp":60,"why":""},
        {"n":0,"label":"0","title":"Preliminaries","xp":10,"why":""},
        {"n":1,"label":"1","title":"Fundamental Group","xp":20,"why":""},
        {"n":2,"label":"2","title":"Covering Spaces","xp":30,"why":""},
        {"n":3,"label":"3","title":"Homology","xp":40,"why":""},
        {"n":4,"label":"4","title":"Cohomology","xp":50,"why":""}]},
       {"id":"synth-la","title":"선형대수 연습","author":"김테스트","edition":"","categories":["linear-algebra"],
        "totalXP":45,"stages":[{"n":1,"label":"1","title":"Vector Spaces","xp":20,"why":""},
        {"n":2,"label":"2","title":"Determinants","xp":25,"why":""}]},
       {"id":"synth-empty","title":"Unscored Book","author":"Nobody","edition":"","categories":["alg-top"],
        "totalXP":0,"stages":[]}]}
      """
    let catalog = try Catalog.decode(Data(synthetic.utf8))
    let topo = catalog.book("synth-top")!
    try check(
      catalog.books.count == 3 && topo.ordered.map(\.label) == ["0", "1", "2", "3", "4", "5"]
        && topo.xpTotal == 210 && catalog.category("alg-top")?.en == "Algebraic Topology",
      "Catalog decodes and orders stages from chapter 0")
    try check(
      rejects { _ = try Catalog.decode(Data(synthetic.replacingOccurrences(of: "\"version\":2", with: "\"version\":1").utf8)) }
        && rejects { _ = try Catalog.decode(Data(synthetic.replacingOccurrences(of: "\"xp\":60", with: "\"xp\":-5").utf8)) },
      "Catalog rejects old versions and negative XP")
    let found = catalog.search("covering")
    try check(
      found.map(\.book.id) == ["synth-top"] && found[0].chapters == [3]
        && catalog.search("COHOMOLOGY tester").first?.book.id == "synth-top"
        && catalog.search("선형").map(\.book.id) == ["synth-la"]
        && catalog.search("김테스트").map(\.book.id) == ["synth-la"]
        && catalog.search("대수적 위상").map(\.book.id) == ["synth-top", "synth-empty"]
        && catalog.search("", category: "linear-algebra").map(\.book.id) == ["synth-la"]
        && catalog.search("").last?.book.id == "synth-empty" && catalog.search("homotopy").isEmpty,
      "Search title, author, field and chapter titles, case-insensitive with Hangul")
    let bundledURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Resources/catalog.json")
    let bundled = try Catalog.decode(Data(contentsOf: bundledURL))
    let keys = Set(bundled.categories.map(\.key))
    try check(
      bundled.books.contains(where: \.scored)
        && bundled.books.allSatisfy { b in
          b.categories.allSatisfy(keys.contains)
            && bundled.search(b.title).contains { $0.book.id == b.id }
        }, "Bundled catalog decodes with valid fields and every book is findable")
    var linked = Project()
    try linked.link(topo, catalogVersion: catalog.version)
    try linked.plan(from: 4, through: 6, finished: true)
    try check(
      linked.title == "Synthetic Topology Notes" && linked.chapters == 6 && linked.baseline == 3
        && linked.target == 6 && linked.done == [1, 2, 3] && linked.chapterXP == 0
        && linked.goalXP == 150 && linked.chapterName(1) == "0. Preliminaries"
        && linked.book?.chapters[5].title == "Characteristic Classes",
      "Linking a book sets chapters, titles, goal range and cleared history without XP")
    var credited = linked
    try credited.plan(from: 4, through: 6, finished: true, award: true)
    try check(
      credited.baseline == 0 && credited.chapterXP == 60,
      "Optional award credits earlier finished chapters")
    var xpBook = Archive()
    var plain = Project()
    plain.title = "Unlinked notes"
    plain.chapters = 10
    plain.target = 10
    plain.done = [1]
    linked.done.insert(4)
    xpBook.projects = [linked, plain]
    try check(
      Achievement(xpBook).chapters == 40 + 25 && Achievement(xpBook).milestones == 0,
      "Linked chapter uses catalog XP; unlinked chapter keeps 25 XP")
    xpBook.projects[0].done.formUnion([5, 6])
    try check(
      Achievement(xpBook).chapters == 150 + 25 && Achievement(xpBook).milestones == 50,
      "Finishing a catalog goal range adds the 50 XP target bonus")
    let changed = try Catalog.decode(
      Data(
        synthetic.replacingOccurrences(of: "\"xp\":50", with: "\"xp\":500")
          .replacingOccurrences(of: "\"xp\":40", with: "\"xp\":400").utf8))
    var relinked = xpBook.projects[0]
    try relinked.link(changed.book("synth-top")!, catalogVersion: 3)
    let restored = try Files.decode(Files.encode(xpBook))
    try check(
      relinked == xpBook.projects[0] && restored == xpBook && Achievement(restored).chapters == 175,
      "Locked XP survives catalog changes, relinking and disk round trip")
    let grown = synthetic.replacingOccurrences(
      of: "{\"n\":0,", with: "{\"n\":6,\"label\":\"6\",\"title\":\"Bundles\",\"xp\":70},{\"n\":0,"
    ).replacingOccurrences(of: "\"xp\":40", with: "\"xp\":400")
    var regrown = xpBook.projects[0]
    try regrown.link(try Catalog.decode(Data(grown.utf8)).book("synth-top")!, catalogVersion: 3)
    try check(
      regrown.chapters == 7 && regrown.xp(chapter: 4) == 40 && regrown.xp(chapter: 7) == 70
        && regrown.chapterName(7) == "6. Bundles",
      "Re-linking a grown book keeps XP of completed chapters")
    var tooShort = plain
    tooShort.done = [9]
    try check(
      rejects { try tooShort.link(catalog.book("synth-la")!, catalogVersion: 2) }
        && tooShort.book == nil && tooShort.chapters == 10
        && rejects { try tooShort.link(catalog.book("synth-empty")!, catalogVersion: 2) },
      "Linking refuses unscored books and never drops completed chapters")
    var tampered = xpBook
    tampered.projects[0].book?.chapters.removeLast()
    var negative = xpBook
    negative.projects[0].book?.chapters[0].xp = -1
    try check(
      rejects { _ = try Files.encode(tampered) } && rejects { _ = try Files.encode(negative) },
      "Reject linked books whose chapters or XP are inconsistent")
    let oldJSON = """
      {"version":3,"entries":[],"logs":[],"winterLoaded":false,"projects":[{"id":"6F1C2E52-7A86-4A55-9D3C-0F4B8C1A2B3C",
      "title":"옛 교재","kind":"Study","goal":"","notes":"","chapters":10,"baseline":2,"target":5,"done":[1,2,3,4],
      "estimate":0,"weekly":0,"progress":"","weeklyGoal":"","questions":"","ideas":"","stage":"Exploring",
      "paper":"Not started"}]}
      """
    let old = try Files.decode(Data(oldJSON.utf8))
    let reencoded = String(decoding: try Files.encode(old), as: UTF8.self)
    try check(
      old.projects[0].book == nil && Achievement(old).chapters == 50 && !reencoded.contains("\"book\""),
      "Planner JSON from 1.1 loads unchanged with 25 XP chapters")
    // Atlas home screen: regions, attribution, statuses, roads and layout.
    let atlasJSON = """
      {"version":2,"eras":[{"key":"ancient","ko":"고대 그리스","en":"Ancient Greece","years":"BC 300","style":"메안더"}],
      "categories":[
       {"key":"set-theory","ko":"집합론","en":"Set Theory","era":"stone-age"},
       {"key":"linear-algebra","ko":"선형대수","en":"Linear Algebra"},
       {"key":"group-theory","ko":"군론 일반","en":"General Group Theory"},
       {"key":"basic-analysis","ko":"기초 해석학","en":"Basic Analysis","era":"ancient","origin":"테스트 기원"},
       {"key":"alg-top","ko":"대수적 위상수학","en":"Algebraic Topology"},
       {"key":"diff-geom","ko":"미분기하","en":"Differential Geometry"},
       {"key":"tropical","ko":"열대기하","en":"Tropical Geometry"}],
      "books":[
       {"id":"a1","title":"First Analysis","author":"A","categories":["basic-analysis"],"stages":[
        {"n":1,"label":"1","title":"Numbers","xp":20},{"n":2,"label":"2","title":"Limits","xp":30}]},
       {"id":"a2","title":"Second Analysis","author":"B","categories":["basic-analysis"],"stages":[
        {"n":1,"label":"1","title":"Series","xp":200},{"n":2,"label":"2","title":"Integrals","xp":250}]},
       {"id":"a3","title":"Light Analysis","author":"C","categories":["basic-analysis"],"stages":[
        {"n":1,"label":"1","title":"Sets","xp":15}]},
       {"id":"la","title":"선형대수와 군","author":"D","categories":["linear-algebra","group-theory"],"stages":[
        {"n":1,"label":"1","title":"벡터공간","xp":40},{"n":2,"label":"2","title":"군","xp":60}]},
       {"id":"top","title":"Topology Tower","author":"E","categories":["alg-top","diff-geom"],"stages":[
        {"n":1,"label":"1","title":"Spaces","xp":700},{"n":2,"label":"2","title":"Bundles","xp":800}]},
       {"id":"ruin","title":"Unscored Ruin","author":"F","categories":["basic-analysis"],"stages":[]},
       {"id":"trop","title":"Tropical Notes","author":"G","categories":["tropical"],"stages":[
        {"n":1,"label":"1","title":"Tropical Semirings","xp":50}]}],
      "roads":[
       {"from":"a1","to":"a2","kind":"prereq","why":"기초 다음"},
       {"from":"a1","to":"la","kind":"bridge","why":"다리"},
       {"from":"a1","to":"ghost","kind":"prereq"},
       {"from":"a1","to":"a2","kind":"prereq"},
       {"from":"a2","to":"a2","kind":"next"},
       {"from":"a3","to":"top","kind":"teleport"}]}
      """
    let atlasCatalog = try Catalog.decode(Data(atlasJSON.utf8))
    let empty = AtlasSummary(Archive(), catalog: atlasCatalog)
    let analysis = empty.region("basic-analysis")!
    try check(
      atlasCatalog.usableRoads.map { "\($0.from)>\($0.to)" } == ["a1>a2", "a1>la"]
        && (try Catalog.decode(Data(synthetic.utf8))).usableRoads.isEmpty,
      "Roads with unknown books, loops, repeats or kinds are ignored; old catalogs have none")
    try check(
      empty.xp == 0 && empty.regions.count == 7 && empty.books.values.allSatisfy { $0.status == .unexplored }
        && analysis.members == ["a1", "a2", "a3", "ruin"] && analysis.scored == 3 && analysis.progress == 0
        && !analysis.suggestedByRoad && analysis.suggestions == ["a3", "a1", "a2"]
        && empty.region("tropical")?.area == "other",
      "Empty planner: all unexplored, fallback suggestions skip unmet prerequisites")
    try check(
      empty.region("linear-algebra")!.members == ["la"] && empty.region("group-theory")!.members == ["la"]
        && empty.region("linear-algebra")!.settled == ["la"] && empty.region("group-theory")!.settled.isEmpty,
      "A book counts in every field but settles only in its primary field")
    let ruin = empty.books["ruin"]!
    try check(
      ruin.tier == 0 && !ruin.scored && !empty.regions.contains { $0.suggestions.contains("ruin") }
        && empty.books["a1"]!.tier == 1 && empty.books["top"]!.tier == 4,
      "Unscored books are ruins and never suggested; settlement size follows total XP")
    let repeatLayout = AtlasSummary(Archive(), catalog: atlasCatalog)
    let points = empty.regions.flatMap(\.settled).map { "\(empty.books[$0]!.x),\(empty.books[$0]!.y)" }
    try check(
      repeatLayout.books == empty.books && repeatLayout.regions == empty.regions
        && Set(points).count == points.count && empty.books["a2"]!.x > empty.books["a1"]!.x
        && empty.regions.allSatisfy { r in
          r.settled.allSatisfy { id in
            let b = empty.books[id]!
            return b.x > r.frame.x && b.x < r.frame.x + r.frame.w && b.y > r.frame.y
              && b.y < r.frame.y + r.frame.h
          }
        } && empty.width > 0 && empty.height > 0,
      "Map layout is deterministic, roads set the column order, settlements stay in their region")
    var atlasPlan = Archive()
    var analysisBook = Project()
    try analysisBook.link(atlasCatalog.book("a1")!, catalogVersion: 2)
    analysisBook.done = [1, 2]
    var group = Project()
    try group.link(atlasCatalog.book("la")!, catalogVersion: 2)
    group.done = [1]
    var unlinkedBook = Project()
    unlinkedBook.title = "Unlinked"
    unlinkedBook.chapters = 3
    unlinkedBook.target = 3
    unlinkedBook.done = [1]
    atlasPlan.projects = [analysisBook, group, unlinkedBook]
    let atlas = AtlasSummary(atlasPlan, catalog: atlasCatalog)
    let fieldXP = atlas.regions.reduce(0) { $0 + $1.xp } + atlas.unplacedXP
    try check(
      atlas.region("linear-algebra")!.xp == 40 && atlas.region("group-theory")!.xp == 0
        && atlas.region("basic-analysis")!.xp == 50 && fieldXP == 90 && atlas.xp == 90
        && Achievement(atlasPlan).chapters == 90 + 25,
      "Field XP goes to the primary field only and sums to the linked chapter XP")
    let la = atlas.books["la"]!
    try check(
      atlas.books["a1"]!.status == .cleared && atlas.books["a1"]!.next == nil
        && la.status == .inProgress && la.next == AtlasStage(n: 2, name: "2. 군", xp: 60)
        && atlas.region("group-theory")!.inProgress == 1 && atlas.region("basic-analysis")!.cleared == 1
        && atlas.region("basic-analysis")!.progress == 2.0 / 5.0,
      "Cleared and in-progress books, next stage and field progress")
    try check(
      atlas.roads.filter(\.ahead).map(\.to) == ["a2"] && atlas.region("basic-analysis")!.suggestedByRoad
        && atlas.region("basic-analysis")!.suggestions == ["a2"]
        && atlas.region("group-theory")!.suggestions.isEmpty,
      "Roads from a cleared book to an unexplored one become the suggested next books")
    var stray = atlasPlan
    var gone = Project()
    try gone.link(topo, catalogVersion: 2)
    gone.done = [1]
    var legacyLink = group
    legacyLink.id = UUID()
    legacyLink.book?.categories = nil
    legacyLink.done = [1, 2]
    var nowhere = gone
    nowhere.id = UUID()
    nowhere.book?.id = "retired-book"
    nowhere.book?.categories = []
    stray.projects += [gone, legacyLink, nowhere]
    let strayAtlas = AtlasSummary(stray, catalog: atlasCatalog)
    try check(
      strayAtlas.books["synth-top"]?.inCatalog == false && strayAtlas.region("alg-top")!.xp == 10
        && strayAtlas.region("alg-top")!.settled == ["top", "synth-top"] && strayAtlas.unplacedXP == 10
        && strayAtlas.books["la"]!.status == .cleared && strayAtlas.region("linear-algebra")!.xp == 40 + 100
        && strayAtlas.xp == 50 + 140 + 10 + 10
        && strayAtlas.xp == strayAtlas.regions.reduce(0) { $0 + $1.xp } + strayAtlas.unplacedXP,
      "Links missing from the catalog or made before the atlas are still attributed once")
    try check(
      empty.region("basic-analysis")?.era?.en == "Ancient Greece"
        && empty.region("basic-analysis")?.origin == "테스트 기원"
        && empty.region("set-theory")?.era == nil && empty.region("tropical")?.era == nil
        && bundled.categories.allSatisfy { $0.era == nil || bundled.era(of: $0.key) != nil }
        && AtlasSummary(Archive(), catalog: bundled).regions.allSatisfy {
          $0.era == bundled.era(of: $0.key)
        },
      "Every field's era resolves; missing or unknown eras fall back to the default style")
    // Unlocks and quests: AND-groups of OR-alternatives over every atom kind; unknown atoms never match.
    var gameJSON = try JSONSerialization.jsonObject(with: Data(atlasJSON.utf8)) as! [String: Any]
    gameJSON["unlocks"] = [
      ["field": "linear-algebra", "requires": [] as [Any]],
      ["field": "linear-algebra", "requires": [[["regions": 99]]]],
      ["field": "basic-analysis", "requires": [] as [Any]],
      ["field": "group-theory", "requires": [[["field": "linear-algebra", "xp": 40]]], "why": "선형대수 다음"],
      ["field": "alg-top", "requires": [[["field": "basic-analysis", "xp": 100], ["book": "la"]], [["regions": 2]]]],
      ["field": "diff-geom", "requires": [[["field": "basic-analysis", "xp": 50]]]],
      ["field": "set-theory", "requires": [[["field": "nowhere", "xp": 1]]]],
      ["field": "tropical", "requires": "bad"],
      ["field": "ghost-field", "requires": [] as [Any]],
      ["field": "basic-analysis"],
      ["requires": [[["xp": 1]]]],
    ]
    gameJSON["quests"] = [
      ["id": "q-total", "name": "첫걸음", "requires": [[["xp": 50]]], "title": "견습 탐험가"],
      ["id": "q-book", "name": "첫 정복", "requires": [[["book": "a1"]]], "title": "정착민"],
      ["id": "q-regions", "name": "두 갈래", "requires": [[["regions": 2]]]],
      ["id": "q-odd", "name": "수수께끼", "requires": [[["wizard": 3]], [["xp": 0]]], "title": "마법사"],
      ["id": "q-any", "name": "한 우물", "requires": [[["any": 20]]], "title": "장인"],
    ]
    let game = try Catalog.decode(try JSONSerialization.data(withJSONObject: gameJSON))
    let fresh = AtlasProgress(AtlasSummary(Archive(), catalog: game), catalog: game)
    try check(
      fresh.state("linear-algebra") == .open && fresh.state("basic-analysis") == .open
        && ["group-theory", "alg-top", "diff-geom", "set-theory", "tropical"].allSatisfy { fresh.state($0) == .locked }
        && fresh.quests.allSatisfy { !$0.done } && fresh.titles.isEmpty
        && fresh.challenges.map { "\($0.field):\($0.reason.rawValue):\($0.starter ?? "")" }
          == ["alg-top:closest:top", "linear-algebra:open:la", "basic-analysis:open:a3"],
      "New planner: open fields only, every locked field equally far, starters are the lightest open books")
    var gamePlan = Archive()
    var clearedA1 = Project()
    try clearedA1.link(game.book("a1")!, catalogVersion: 2)
    clearedA1.done = [1, 2]
    var halfLA = Project()
    try halfLA.link(game.book("la")!, catalogVersion: 2)
    halfLA.done = [1]
    gamePlan.projects = [clearedA1, halfLA]
    let played = AtlasProgress(AtlasSummary(gamePlan, catalog: game), catalog: game)
    let algTop = played.fields["alg-top"]!
    try check(
      played.state("group-theory") == .unlocked && played.state("diff-geom") == .unlocked
        && played.state("alg-top") == .locked && abs(algTop.requirement.remaining - 0.25) < 1e-9
        && algTop.requirement.text == "기초 해석학 100 XP (50/100) 또는 『선형대수와 군』 완주 (1/2)"
        && played.state("set-theory") == .locked && played.state("tropical") == .locked
        && played.fields["tropical"]!.requirement.text == "알 수 없는 조건 (0/1)"
        && played.fields["group-theory"]!.why == "선형대수 다음",
      "Field unlocks: AND of OR groups, field XP, books and visited fields; unknown fields and shapes stay locked")
    try check(
      played.quests.map(\.done) == [true, true, true, false, true] && played.titles == ["견습 탐험가", "정착민", "장인"]
        && played.quests[3].requirement.text == "알 수 없는 조건 (0/1)",
      "Quests count total XP, cleared books, visited fields and the best field; unknown atoms are unmet")
    try check(
      played.challenges.map { "\($0.field):\($0.reason.rawValue):\($0.starter ?? "")" }
        == ["alg-top:closest:top", "diff-geom:unlocked:top"],
      "Next challenge: the locked field closest to opening, then unlocked fields not yet visited")
    var announced = gamePlan
    let firstLook = AtlasProgress.announce(&announced, catalog: game)
    let secondLook = AtlasProgress.announce(&announced, catalog: game)
    let laIndex = announced.projects.firstIndex { $0.id == halfLA.id }!
    announced.projects[laIndex].done = [1, 2]
    let unlockedNow = AtlasProgress.announce(&announced, catalog: game)
    let reloaded = try Files.decode(try JSONEncoder().encode(announced))
    try check(
      firstLook == [] && secondLook == nil
        && announced.atlas!.announced.prefix(2) == ["field:group-theory", "field:diff-geom"]
        && unlockedNow?.map(\.text) == ["새 지역 개방: 대수적 위상수학!"]
        && AtlasProgress.announce(&announced, catalog: game) == nil && reloaded.atlas == announced.atlas,
      "Older data announces nothing retroactively; a new unlock is announced once and saved")
    let lockedMap = AtlasSummary(gamePlan, catalog: game)
    let lockedPixels = AtlasPixels.render(lockedMap, night: false, locked: ["alg-top"])
    let lockFrame = lockedMap.region("alg-top")!.frame
    let lockX = AtlasPixels.d(lockFrame.x) + AtlasPixels.d(lockFrame.w) / 2
    let lockY = AtlasPixels.d(lockFrame.y) + 12 + (AtlasPixels.d(lockFrame.h) - 12) / 2
    try check(
      lockedPixels != AtlasPixels.render(lockedMap, night: false)
        && lockedPixels.px[(lockY - 9) * lockedPixels.w + lockX] == AtlasPixels.day.paper
        && lockedPixels.px[(lockY - 8) * lockedPixels.w + lockX - 3] == AtlasPixels.day.ink,
      "Locked fields lie under fog with a padlock tile")
    try check(
      bundled.usableRoads.count == (bundled.roads ?? []).count,
      "Every road in the bundled catalog connects known books")
    let world = AtlasSummary(Archive(), catalog: bundled)
    let settledAll = world.regions.flatMap(\.settled)
    try check(
      world.regions.allSatisfy { $0.area != "other" } && world.regions.count == bundled.categories.count
        && settledAll.count == bundled.books.filter { !$0.categories.isEmpty }.count
        && Set(settledAll.map { "\(world.books[$0]!.x),\(world.books[$0]!.y)" }).count == settledAll.count,
      "Bundled catalog: every field is in an area and every book has its own settlement")
    let worldGame = AtlasProgress(world, catalog: bundled)
    let atoms = ((bundled.unlocks ?? []).map(\.requires) + (bundled.quests ?? []).map(\.requires)).flatMap(\.groups).flatMap { $0 }
    try check(
      (bundled.unlocks ?? []).count == bundled.categories.count && !(bundled.quests ?? []).isEmpty
        && !atoms.contains { $0.kind == .unknown }
        && world.regions.filter { worldGame.state($0.key) == .open }.count >= 1
        && worldGame.challenges.first?.reason == .closest,
      "Bundled catalog: every field has an unlock rule and every condition is understood")
    // Pixel map: deterministic, roads between fields routed around the regions and bundled.
    let routes = AtlasRoutes(world)
    let worldPixels = AtlasPixels.render(world, night: false, routes: routes)
    let cols = routes.cols
    func inside(_ cell: Int) -> Bool {
      let x = Double(cell % cols) * 16 + 8, y = Double(cell / cols) * 16 + 8
      return world.regions.contains {
        x > $0.frame.x && x < $0.frame.x + $0.frame.w && y > $0.frame.y && y < $0.frame.y + $0.frame.h
      }
    }
    let trunkCells = routes.trunks.flatMap(\.cells)
    try check(
      worldPixels.w == Int(world.width / 4) && worldPixels.h == Int(world.height / 4)
        && worldPixels == AtlasPixels.render(world, night: false)
        && worldPixels.checksum != AtlasPixels.render(world, night: true).checksum,
      "The pixel map is the layout at one dot per four units and renders the same every time")
    try check(
      !routes.trunks.isEmpty
        && routes.trunks.allSatisfy { t in
          !t.cells.isEmpty
            && zip(t.cells, t.cells.dropFirst()).allSatisfy { abs($0 - $1) == 1 || abs($0 - $1) == cols }
        }
        && Double(trunkCells.filter(inside).count) < 0.1 * Double(trunkCells.count)
        && Set(trunkCells).count < trunkCells.count
        && Set(routes.trunks.map { $0.a + $0.b }).count == routes.trunks.count,
      "Roads between fields follow connected grid paths, keep out of other regions and share trunks")
    try check(
      routes.gates.allSatisfy { g in
        let f = world.region(g.region)!.frame
        let x = Double(g.x * 4), y = Double(g.y * 4)
        return (x < f.x || x > f.x + f.w || y < f.y || y > f.y + f.h)
          && x > f.x - 32 && x < f.x + f.w + 32 && y > f.y - 32 && y < f.y + f.h + 32
          && !g.targets.isEmpty
      },
      "Each signpost stands just outside its region and names at least one other field")
    try check(
      world.regions.allSatisfy { r in
        r.settled.allSatisfy { AtlasPixels.d(world.books[$0]!.y) - 12 > AtlasPixels.d(r.frame.y) + 12 }
      },
      "Settlements stay below each field's name plaque")
    let probe = world.books[world.order.first!]!
    try check(
      world.hit(probe.x, probe.y).book == world.order.first
        && world.hit(probe.x, probe.y).region == world.regions.first { $0.settled.contains(world.order.first!) }?.key
        && world.hit(4, 4).book == nil && world.hit(4, 4).region == nil,
      "Tapping the map finds the settlement under the finger, else its region")
    // Phone: linking, duplicate completion, resend and an older page.
    var linkData = phoneData
    let linkOp = PhoneOperation(
      id: UUID(), action: "link", title: "", book: "synth-top", stages: 6, from: 2, through: 4,
      finished: true)
    let first = PhoneOperation(id: UUID(), action: "chapter", project: linkOp.id, chapter: 2, marked: true)
    let again = PhoneOperation(id: UUID(), action: "chapter", project: linkOp.id, chapter: 2, marked: true)
    let linkQueue = PhoneQueue(pair: pair, operations: [linkOp, first, again])
    try PhoneLink.merge(linkQueue, into: &linkData, catalog: catalog)
    let phoneBook = linkData.projects.first { $0.id == linkOp.id }
    let xpAfterLink = Achievement(linkData).total
    try check(
      phoneBook?.book?.id == "synth-top" && phoneBook?.baseline == 1 && phoneBook?.target == 4
        && phoneBook?.done == [1, 2] && xpAfterLink == Achievement(phoneData).total + 20,
      "Phone links a catalog book; a chapter completed twice counts once")
    try PhoneLink.merge(linkQueue, into: &linkData, catalog: changed)
    let macSide = linkData.projects.firstIndex { $0.id == linkOp.id }!
    linkData.projects[macSide].done.insert(3)
    let both = PhoneOperation(id: UUID(), action: "chapter", project: linkOp.id, chapter: 3, marked: true)
    try PhoneLink.merge(PhoneQueue(pair: pair, operations: [both]), into: &linkData, catalog: catalog)
    try PhoneLink.merge(PhoneQueue(pair: pair, operations: [both]), into: &linkData, catalog: catalog)
    try check(
      linkData.projects.filter { $0.id == linkOp.id }.count == 1
        && Achievement(linkData).total == xpAfterLink + 30,
      "Resent link and a chapter completed on both devices do not double-count XP")
    let unknown = PhoneOperation(id: UUID(), action: "link", book: "missing", stages: 1, from: 1, through: 1)
    let mismatch = PhoneOperation(id: UUID(), action: "link", book: "synth-la", stages: 9, from: 1, through: 1)
    let olderMac = PhoneOperation(id: UUID(), action: "link", book: "synth-la", stages: 2, from: 1, through: 2)
    let before = linkData
    try PhoneLink.merge(PhoneQueue(pair: pair, operations: [unknown, mismatch]), into: &linkData, catalog: catalog)
    try PhoneLink.merge(PhoneQueue(pair: pair, operations: [olderMac]), into: &linkData, catalog: nil)
    try check(
      linkData.projects == before.projects
        && [unknown, mismatch, olderMac].allSatisfy {
          linkData.phone?.receipts[$0.id.uuidString]?.isEmpty == false
        }, "Unknown or mismatched catalog links are reported without changing data")
    let legacyQueue = """
      {"kind":"phone-edits","format":1,"pair":"\(pair.uuidString)","operations":[
      {"id":"\(UUID().uuidString)","action":"chapter","project":"\(linkOp.id.uuidString)","chapter":4,"marked":true}]}
      """
    try PhoneLink.merge(
      try JSONDecoder().decode(PhoneQueue.self, from: Data(legacyQueue.utf8)), into: &linkData,
      catalog: nil)
    let afterLegacy = linkData.projects.first { $0.id == linkOp.id }!
    try check(
      afterLegacy.done.contains(4) && afterLegacy.book == phoneBook?.book
        && Achievement(linkData).total == xpAfterLink + 30 + 40 + 50,
      "Edits from the 1.1 phone page keep the locked textbook and earn its XP")
    phoneData = linkData
    // Mobile fixture: one cleared book with a road leading on, and one book in progress.
    if let road = bundled.usableRoads.first(where: { $0.kind != "bridge" && bundled.book($0.from)!.scored }),
      let other = bundled.books.first(where: { $0.scored && $0.id != road.from && $0.id != road.to && $0.stages.count > 2 })
    {
      var done = Project()
      try done.link(bundled.book(road.from)!, catalogVersion: bundled.version)
      done.done = Set(1...done.chapters)
      done.target = done.chapters
      var going = Project()
      try going.link(other, catalogVersion: bundled.version)
      try going.plan(from: 2, through: going.chapters, finished: true)
      going.done.insert(2)
      phoneData.projects += [done, going]
      let map = AtlasSummary(phoneData, catalog: bundled)
      try check(
        map.roads.contains { $0.ahead && $0.from == road.from } && map.books[other.id]?.status == .inProgress,
        "Fixture atlas shows a road ahead from the cleared book")
      let progress = AtlasProgress(map, catalog: bundled)
      let locked = Set(map.regions.map(\.key).filter { progress.state($0) == .locked })
      let day = AtlasPixels.render(map, night: false, locked: locked)
      let night = AtlasPixels.render(map, night: true, locked: locked)
      let doneBook = map.books[road.from]!
      let fogID = map.order.first { map.books[$0]!.status == .unexplored && map.books[$0]!.scored }!
      let fogBook = map.books[fogID]!
      let fogPal = AtlasPixels.eras[map.regions.first { $0.settled.contains(fogID) }!.era?.key ?? ""]!
      func near(_ b: AtlasBook, _ c: UInt32, in image: AtlasPixels) -> Bool {
        let x = AtlasPixels.d(b.x), y = AtlasPixels.d(b.y)
        return (y - 18...y + 6).contains { yy in (x - 18...x + 18).contains { image.px[yy * image.w + $0] == c } }
      }
      try check(
        near(doneBook, AtlasPixels.day.banner, in: day) && near(fogBook, AtlasPixels.mix(fogPal[5], AtlasPixels.day.fog), in: day)
          && near(doneBook, AtlasPixels.night.banner, in: night),
        "Cleared books fly a flag and unexplored books are drawn faded, by day and night")
      if let path = ProcessInfo.processInfo.environment["PLANNER_ATLAS_PIXELS"] {
        for (name, image) in [("day", day), ("night", night)] {
          var ppm = Data("P6 \(image.w) \(image.h) 255\n".utf8)
          for c in image.px { ppm.append(contentsOf: [UInt8(c >> 16 & 255), UInt8(c >> 8 & 255), UInt8(c & 255)]) }
          try ppm.write(to: URL(fileURLWithPath: path + "-" + name + ".ppm"))
        }
      }
      if let path = ProcessInfo.processInfo.environment["PLANNER_ATLAS_FIXTURE"] {
        var regionRows: [[String: Any]] = []
        for r in map.regions {
          regionRows.append([
            "key": r.key, "members": r.members, "settled": r.settled, "inProgress": r.inProgress,
            "cleared": r.cleared, "unexplored": r.unexplored, "scored": r.scored, "xp": r.xp,
            "progress": (r.progress * 10000).rounded() / 10000, "suggestions": r.suggestions,
            "suggestedByRoad": r.suggestedByRoad, "era": r.era?.key ?? "",
            "frame": [r.frame.x, r.frame.y, r.frame.w, r.frame.h],
          ])
        }
        var bookRows: [String: Any] = [:]
        for (id, b) in map.books {
          bookRows[id] = [b.x, b.y, b.status.rawValue, b.tier, b.done, b.next?.name ?? "", b.next?.xp ?? -1] as [Any]
        }
        let atlasFixture: [String: Any] = [
          "width": map.width, "height": map.height, "xp": map.xp, "unplacedXP": map.unplacedXP,
          "regions": regionRows, "books": bookRows,
          "ahead": map.roads.filter(\.ahead).map { $0.from + ">" + $0.to },
          "game": [
            "fields": map.regions.map { r -> [Any] in
              let f = progress.fields[r.key]!
              return [r.key, f.state.rawValue, (f.requirement.remaining * 10000).rounded() / 10000, f.requirement.text]
            },
            "quests": progress.quests.map { [$0.id, $0.done, $0.requirement.text] as [Any] },
            "challenges": progress.challenges.map { [$0.field, $0.reason.rawValue, $0.starter ?? ""] },
            "achieved": progress.achieved(map, catalog: bundled).map { [$0.id, $0.text] },
          ],
          "pixels": [
            "width": day.w, "height": day.h, "day": day.checksum, "night": night.checksum,
          ],
        ]
        try JSONSerialization.data(withJSONObject: atlasFixture, options: [.sortedKeys])
          .write(to: URL(fileURLWithPath: path))
      }
    }
    let output = try PhoneLink.snapshot(phoneData, now: d(2027,1,15))
    let projection = try JSONSerialization.jsonObject(with: output) as! [String:Any]
    try check(projection["pair"] as? String == pair.uuidString && projection["xp"] as? Int == Achievement(phoneData).total && projection["logs"] == nil && projection["clock"] == nil, "Projection contains receipts and XP and excludes raw focus history")
    let dataText = String(decoding: output, as: UTF8.self)
    try check(!dataText.contains("research-private-test"), "Private research notes excluded from snapshot")
    let rows = projection["projects"] as! [[String: Any]]
    let linkedRow = rows.first { $0["id"] as? String == linkOp.id.uuidString }
    let plainRow = rows.first { $0["id"] as? String == mobileBook.id.uuidString }
    try check(
      (linkedRow?["chapterTitles"] as? [String])?.first == "Preliminaries"
        && linkedRow?["chapterXP"] as? [Int] == [10, 20, 30, 40, 50, 60]
        && linkedRow?["done"] as? [Int] == [1, 2, 3, 4] && plainRow?["book"] == nil
        && plainRow?["done"] != nil,
      "Snapshot adds chapter titles and XP for linked books only")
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
