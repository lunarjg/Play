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
    let sun = Dates.displayCalendar(sundayFirst: true, zone: zone)
    try check(Dates.weeks(d(2026, 2, 1), weekly: false, in: sun).count == 4, "Sunday-first four-week February")
    try check(Dates.weeks(d(2026, 8, 1), weekly: false, in: sun).count == 6, "Sunday-first six-week August")
    try check(Dates.weeks(d(2027, 1, 1), weekly: true, in: sun) == [d(2026, 12, 27)], "Sunday across New Year")
    try check(Dates.week(d(2026, 3, 14), in: sun) == d(2026, 3, 8), "Sunday across daylight saving")
    try check(Dates.weekdayLabels(from: d(2026, 3, 8), in: sun) == ["일","월","화","수","목","금","토"],
      "Sunday timetable labels")
    try check(Dates.weekdayLabels(from: d(2026, 3, 9), in: c, english: true) == ["MON","TUE","WED","THU","FRI","SAT","SUN"],
      "Monday calendar labels")
    let seoulClock = Dates.calendar(TimeZone(identifier: "Asia/Seoul")!)
    do {
      let base = d(2028, 2, 28)
      func parse(_ text: String) throws -> Entry {
        try QuickSchedule.parse(text, base: base, now: d(2026, 12, 31), in: c)
      }
      let ranged = try parse("다음 주 월요일 오후 3시부터 5시 반까지 수업")
      try check(ranged.start == d(2027, 1, 4).addingTimeInterval(54000)
        && ranged.end == d(2027, 1, 4).addingTimeInterval(63000) && ranged.title == "수업", "Weekday and Korean time range")
      let sunday = try QuickSchedule.parse("이번 주 일요일 모임", base: base, now: d(2026, 12, 31), in: sun)
      try check(sunday.start == d(2026, 12, 27) && (try parse("이번 주 일요일 모임")).start == d(2027, 1, 3), "Quick add respects Sunday and Monday week settings")
      let weekly = try parse("매주 월요일 23:30~01:00 집중")
      try check(weekly.frequency == .weekly && weekly.start == base.addingTimeInterval(84600)
        && weekly.end == d(2028, 2, 29).addingTimeInterval(3600), "Weekly overnight range from base date")
      let lunch = try parse("오전 11시-1시 점심")
      try check(lunch.end == base.addingTimeInterval(46800), "Implicit noon crossing")
      try check(try parse("화요일 09:10 – 10:30 회의").start == d(2028, 2, 29).addingTimeInterval(33000), "Bare weekday uses selected date")
      for bad in ["14:00~14:00 회의", "10:00~25:30 수업", "3시부터 종료 미정"] {
        try check(rejects { _ = try parse(bad) }, "Reject invalid time range " + bad)
      }
      let quick = try parse("내일 오후 3시 수학 공부 2시간")
      try check(quick.title == "수학 공부" && quick.start == d(2027, 1, 1).addingTimeInterval(54000)
        && quick.end == quick.start?.addingTimeInterval(7200), "Quick add crosses year with explicit duration")
      let leap = try parse("2월 29일 14:30 세미나 90분")
      try check(leap.start == d(2028, 2, 29).addingTimeInterval(52200) && leap.end == d(2028, 2, 29).addingTimeInterval(57600), "Leap date and minute duration")
      let noon = try parse("오후 12시 반 점심 1시간 15분")
      try check(noon.start == base.addingTimeInterval(45000) && noon.end == base.addingTimeInterval(49500), "Korean noon and combined duration")
      try check(try parse("오전 12시 자정").start == base, "Korean midnight")
      try check(try parse("모레 시험").start == d(2027, 1, 2), "All-day relative date")
      try check(try parse("수학 2시간").title == "수학 2시간", "Title without clock stays intact")
      for bad in ["내일 오후 3시", "25:00 수업", "오전 13시 세미나", "2월 30일 시험", "10:00 공부 0분", "2026년 3월 8일 02:30 점검"] {
        try check(rejects { _ = try parse(bad) }, "Reject invalid quick input " + bad)
      }
      var source = quick
      source.status = .completed
      source.projectID = UUID()
      source.countdown = true
      source.frequency = .weekly
      let raw = try JSONEncoder().encode([ScheduleTemplate(source)])
      let template = try ScheduleTemplate.read(raw)[0]
      let copy = try template.draft(on: base, projects: [], in: c)
      try check(copy.id != source.id && copy.start == base.addingTimeInterval(54000)
        && copy.status == .confirmed && copy.projectID == nil && copy.countdown == nil
        && copy.frequency == .none && copy.title == source.title, "Template reuses clock without stale associations")
      var exam = try parse("시험")
      exam.end = d(2028, 3, 1)
      exam.countdown = true
      let span = try ScheduleTemplate(exam).draft(on: d(2026, 3, 7), projects: [], in: c)
      try check(span.end == d(2026, 3, 9), "All-day template keeps inclusive span across DST")
      try check(Countdown.upcoming([exam, source], today: d(2028, 2, 26), in: c).map { $0.label } == ["D-2"]
        && Countdown.upcoming([exam], today: base, in: c).first?.label == "D-Day"
        && Countdown.upcoming([exam], today: d(2028, 2, 29), in: c).isEmpty, "Countdown honors civil days and expires")
      var series = copy
      series.frequency = .daily
      var adjacent = try parse("17:00 저녁")
      var busy = try parse("16:00 회의")
      let external = Occurrence(item: busy, start: busy.start!, end: busy.end!, externalID: "test")
      busy.status = .cancelled
      try check(ScheduleOverlap.conflicts(for: copy, replacing: nil, entries: [copy, adjacent, busy, exam], external: [external], in: c).map { $0.title } == ["회의"], "Overlap ignores self, boundary, cancellation and all-day")
      adjacent.start = d(2028, 2, 29).addingTimeInterval(57600)
      adjacent.end = adjacent.start?.addingTimeInterval(3600)
      try check(ScheduleOverlap.conflicts(for: adjacent, replacing: nil, entries: [series], external: [], in: c).map { $0.title } == [series.title], "Detect recurring overlap")
      series.excludedDays = [d(2028, 2, 29)]
      try check(ScheduleOverlap.conflicts(for: adjacent, replacing: nil, entries: [series], external: [], in: c).isEmpty, "Ignore skipped recurrence")
      func hits(_ draft: Entry, against other: Entry, now: Date) -> [ScheduleOverlap.Conflict] {
        ScheduleOverlap.conflicts(for: draft, replacing: nil, entries: [other], external: [], in: c, now: now)
      }
      try check(hits(series, against: adjacent, now: base).isEmpty, "Skipped draft day creates no warning")
      series.excludedDays = nil
      try check(hits(series, against: adjacent, now: base).first?.time == adjacent.start, "Conflict on second draft occurrence")
      series.repeatUntil = base
      try check(hits(series, against: adjacent, now: base).isEmpty, "Stop warnings after repeat end")
      series.repeatUntil = nil
      adjacent.frequency = .weekly
      let later = hits(series, against: adjacent, now: d(2028, 3, 1))
      try check(later.count == 1 && later.first?.time == d(2028, 3, 7).addingTimeInterval(57600), "Old series checks next collision once per entry")
      adjacent.frequency = .none
      adjacent.start = Dates.add(90, to: copy.start!, in: c)
      adjacent.end = adjacent.start?.addingTimeInterval(600)
      try check(hits(series, against: adjacent, now: base).isEmpty, "Exclude day beyond 90-day horizon")
    }
    do {
      let day = d(2028, 3, 12) // New York switches to daylight saving overnight.
      func timed(_ hours: String) throws -> Entry {
        try QuickSchedule.parse(hours + " 일정", base: day, in: c)
      }
      let draft = try timed("14:00~15:00")
      var meeting = try timed("14:00~15:00")
      meeting.frequency = .daily
      let before = try timed("13:00~14:00")
      let after = try timed("15:00~16:00")
      func options(_ items: [Entry], at now: Date, external: [Occurrence] = [],
                   replacing original: Occurrence? = nil) -> [DateInterval] {
        ScheduleOverlap.alternatives(for: draft, replacing: original, entries: items, external: external, now: now)
      }
      let choices = options([meeting, draft], at: day)
      try check(choices.count == 3 && choices.first?.start == after.start && choices[1].start == before.start,
        "Nearest alternatives prefer later times and allow touching boundaries")
      try check(choices.allSatisfy { $0.duration == 3600 && c.isDate($0.start, inSameDayAs: day) },
        "Slot duration and civil day survive DST")
      for slot in choices {
        var moved = draft
        moved.start = slot.start
        moved.end = slot.end
        try check(ScheduleOverlap.conflicts(for: moved, replacing: nil, entries: [meeting, draft], external: [], in: c).isEmpty,
          "Suggested draft clears the overlap")
      }
      let apple = Occurrence(item: after, start: after.start!, end: after.end!, externalID: "test")
      try check(options([meeting], at: day, external: [apple]).first?.start == before.start,
        "Loaded external event blocks the later choice")
      try check(options([meeting], at: after.start!.addingTimeInterval(61)).first?.start == after.start!.addingTimeInterval(900),
        "Elapsed time rounded up to next quarter hour")
      let full = try timed("08:00~23:00")
      try check(options([full, meeting], at: day).isEmpty && options([meeting], at: Dates.add(1, to: day, in: c)).isEmpty,
        "No alternatives for a full or past day")
      var cancelled = after
      cancelled.status = .cancelled
      var skipped = after
      skipped.frequency = .daily
      skipped.excludedDays = [day]
      try check(options([meeting, cancelled, skipped], at: day) == choices, "Ignore cancelled and excluded slots")
      let instance = Occurrence(item: after, start: after.start!, end: after.end!)
      try check(options([meeting, after], at: day, replacing: instance) == choices,
        "Original occurrence frees its old time")
      try check(ScheduleOverlap.alternatives(for: meeting, replacing: nil, entries: [], external: [], now: day).isEmpty,
        "No implicit shift of an entire recurring series")
      let long = try timed("08:00~22:30")
      let late = options([long], at: day)
      try check(late.isEmpty, "Do not extend a slot past closing")
    }
    var foreignDay = Entry()
    foreignDay.zone = seoulClock.timeZone.identifier
    foreignDay.start = Dates.day(2028, 2, 29, in: seoulClock)
    try check(foreignDay.displayedStart(in: c) == d(2028, 2, 29), "Search preserves all-day leap date across zones")
    foreignDay.allDay = false
    try check(foreignDay.displayedStart(in: c) == foreignDay.start, "Timed search preserves the instant")
    try check(Entry().displayedStart(in: c) == nil, "No jump date for an undated task")
    var task = Entry()
    task.title = "Send draft"
    task.notes = "private test note"
    task.status = .unscheduled
    task.isTask = true
    var morning = Entry()
    morning.title = "Lecture"
    morning.zone = zone.identifier
    morning.start = d(2027, 3, 13)
    morning.end = morning.start
    morning.frequency = .daily
    let widgetDay = d(2027, 3, 14)
    let agenda = WidgetAgenda.make([task, morning], on: widgetDay, in: c)
    try check(agenda.events.map(\.id) == [morning.id] && agenda.tasks.map(\.id) == [task.id],
      "Widget separates recurring events from undated reminders across DST")
    let many = (0..<6).flatMap { i -> [Entry] in
      var t = Entry()
      t.title = "Task \(i)"
      t.status = .unscheduled
      t.isTask = true
      var e = Entry()
      e.title = "Event \(i)"
      e.zone = zone.identifier
      e.start = widgetDay
      e.end = widgetDay
      return [t, e]
    }
    let large = WidgetAgenda.make(many, on: widgetDay, in: c)
    try check(large.events.count == 4 && large.tasks.count == 4, "Large widget caps each column at four")
    let pages = WidgetMonth.make(many + [task, morning], around: widgetDay, in: c)
    try check(pages.count == 2 && pages[0].days[14]?.count == 7 && pages[0].days[14]?.items.count == 3,
      "Month reports overflow and ignores undated tasks")
    let panelPage = WidgetMonth.make(many + [morning], around: widgetDay, in: c, forPanel: true)
    try check(panelPage[0].days[14]?.items.count == 7 && pages[0].days[14]?.items.count == 3,
      "Expanded calendar shows more titles without changing the widget file")
    try check(pages[0].days[12] == nil && pages[1].days[30]?.items.first?.title == "Lecture",
      "Daily series runs through DST and into next month")
    var monthSpan = morning
    monthSpan.frequency = .none
    monthSpan.start = d(2027, 12, 30)
    monthSpan.end = d(2028, 1, 2)
    monthSpan.isTask = true
    let appleSpan = Occurrence(item: monthSpan, start: monthSpan.start!, end: monthSpan.end!, externalID: "apple")
    let desktopPages = WidgetMonth.make([], around: appleSpan.start, in: c, forPanel: true,
      external: [appleSpan, appleSpan])
    try check(desktopPages[0].days[31]?.count == 1 && desktopPages[1].days[2]?.count == 1,
      "Desktop Apple rows deduplicate and cross year boundaries")
    try check(WidgetMonth.make([], around: appleSpan.start, in: c, external: [appleSpan])
      .allSatisfy { $0.days.isEmpty }, "Keep Apple rows out of widget snapshots")
    let turn = WidgetMonth.make([monthSpan], around: d(2027, 12, 31), in: c)
    try check(turn[0].days[30]?.items.first?.task == true && turn[1].year == 2028
      && turn[1].days[2]?.count == 1 && turn[1].days[3] == nil, "Multi-day task across year boundary")
    monthSpan.allDay = false
    try check(WidgetMonth.make([monthSpan], around: d(2027, 12, 31), in: c)[1].days[2] == nil,
      "Midnight exclusive end does not leak into next day")
    monthSpan.status = .cancelled
    try check(WidgetMonth.make([monthSpan], around: d(2027, 12, 31), in: c).allSatisfy { $0.days.isEmpty },
      "Cancelled records are excluded from monthly pages")
    try check(WidgetMonth.linkDate("2028-2-29", zone: zone) == d(2028, 2, 29)
      && WidgetMonth.linkDate("2027-2-29", zone: zone) == nil, "Calendar links validate leap day")
    let snapshot = try JSONEncoder().encode(agenda)
    try check(try JSONDecoder().decode(WidgetAgenda.self, from: snapshot) == agenda
      && !String(decoding: snapshot, as: UTF8.self).contains(task.notes),
      "Widget snapshot round trip excludes private notes")
    task.setTaskCompleted(true)
    try check(WidgetAgenda.make([task], on: widgetDay, in: c).tasks.isEmpty,
      "Completing a reminder removes it from the widget")
    task.setTaskCompleted(false)
    try check(task.status == .unscheduled, "Reopening an undated reminder restores its status")
    task.start = d(2027, 3, 15)
    task.end = task.start
    task.zone = zone.identifier
    task.status = .tentative
    task.setTaskCompleted(true)
    task.setTaskCompleted(false)
    try check(task.status == .tentative && WidgetAgenda.make([task], on: widgetDay, in: c).tasks.isEmpty
      && WidgetAgenda.make([task], on: d(2027, 3, 16), in: c).tasks.count == 1,
      "Tasks preserve tentative dates and stay visible when overdue")
    var taskArchive = Archive()
    taskArchive.entries = [task]
    try check(try Files.decode(Files.encode(taskArchive)) == taskArchive, "Reminder flag survives backup")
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
    do {
      let repo = Store(folder: tmp.appendingPathComponent("series"))
      var parent = Entry(title: "Class", start: d(2027,3,13), end: d(2027,3,14),
        zone: zone.identifier, frequency: .daily)
      parent.reminder = 30
      try check(repo.save(parent), "Save recurring series")
      let k = Dates.calendar(TimeZone(identifier: "Asia/Seoul")!)
      let occurrences = Layout.occurrences(parent, from: Dates.day(2027,3,13,in:k),
        to: Dates.day(2027,3,16,in:k), in:k)
      let o = occurrences[1]
      var single = o.detached()
      try check(single.start == d(2027,3,14) && single.end == d(2027,3,15)
        && single.reminder == 30 && single.frequency == .none, "Civil all-day detachment across DST and zones")
      single.title = "Lab"
      try check(repo.changeOccurrence(o, to: single) && repo.data.entries.count == 2,
        "Detach one occurrence atomically")
      let saved = Store(folder: repo.folder).data
      try check(saved.entries == repo.data.entries && Layout.occurrences(saved.entries[0],
        from: d(2027,3,13), to: d(2027,3,16), in:c).map(\.start) == [d(2027,3,13),d(2027,3,15)],
        "Skipped days survive restart without shifting neighbors")
      try check(!repo.changeOccurrence(o, to:nil) && repo.undoEvent() && repo.data.entries == [parent],
        "Reject stale occurrence and undo split in one step")
      var timed = Layout.hourlyDraft(day: d(2027,3,13), hour: 9, in:c)!
      timed.title = "Talk"
      timed.frequency = .daily
      try check(repo.save(timed), "Schedule timed recurrence")
      let talk = Layout.occurrences(timed, from:d(2027,3,14), to:d(2027,3,15), in:c)[0]
      try check(repo.changeOccurrence(talk, to:nil) &&
        WidgetAgenda.make(repo.data.entries, on:d(2027,3,14), in:c).events.map(\.title) == ["Class"]
        && repo.undoEvent(), "Widget respects skipped timed occurrence")
      let day = d(2027,3,13)
      func segment(_ start: Int, _ end: Int) -> Occurrence {
        Occurrence(item: Entry(allDay:false), start:day.addingTimeInterval(Double(start*60)),
          end:day.addingTimeInterval(Double(end*60)))
      }
      let fall = Layout.hourlyDraft(day:d(2027,11,7), hour:1, in:c)!
      try check(c.component(.hour, from:fall.end!) == 2, "Repeated fall hour ends on next wall hour")
      let slots = Layout.timed([segment(-30,30),segment(10,50),segment(30,60),
        segment(60,120),segment(1439,1470),o], day:day, in:c)
      try check(slots.map(\.width) == [2,2,2,1,1] && slots[0].lane == slots[2].lane
        && slots[0].top == 0 && slots[4].bottom == 1440, "Clip overnight, reuse lanes and reset independent groups")
      try check(Layout.hourlyDraft(day:d(2027,3,14), hour:2, in:c) == nil
        && Layout.timed([talk], day:d(2027,3,14), in:c).first?.top == 540, "Skip nonexistent hour and align DST week")
    }
    do {
      let day = d(2027,3,14)
      let next = d(2027,3,15)
      try check(TaskBucket.classify(day.addingTimeInterval(-1), on:day, in:c) == .overdue
        && TaskBucket.classify(next.addingTimeInterval(-1), on:day, in:c) == .today
        && TaskBucket.classify(next, on:day, in:c) == nil
        && TaskBucket.classify(nil, on:day, in:c) == .undated, "Task boundaries on a 23-hour day")
      let seoul = Dates.calendar(TimeZone(identifier: "Asia/Seoul")!)
      var deadline = DateComponents(calendar: seoul, timeZone: seoul.timeZone, year:2027, month:3, day:14)
      try check(TaskBucket.deadline(deadline, in:c) == day, "Date-only Apple task retains its civil day")
      deadline.hour = 1
      try check(TaskBucket.deadline(deadline, in:c)! < day, "Timed Apple task respects its source zone")
      deadline.timeZone = nil
      try check(TaskBucket.deadline(deadline, in:c) == day.addingTimeInterval(3600),
        "Floating Apple time follows local clock even with a foreign calendar")
      var recurring = Entry(title:"Read", start:d(2027,3,1), end:d(2027,3,1),
        zone:zone.identifier, isTask:true, frequency:.daily)
      var overlapping = recurring
      overlapping.end = d(2027,3,2)
      let distinct = LocalTodayTask.make([overlapping], on:day, in:c)
      try check(distinct.count == 1 && distinct.first?.due == day,
        "Only the occurrence starting today can be completed from overlapping tasks")
      let backlog = Entry(title:"Yesterday", start:d(2027,3,13), end:d(2027,3,13),
        zone:zone.identifier, isTask:true)
      let someday = Entry(title:"Later", status:.unscheduled, isTask:true)
      let rows = LocalTodayTask.make([recurring,backlog,someday,Entry(title:"Event")], on:day, in:c)
      try check(rows.map(\.bucket) == [.today,.overdue,.undated], "Separate local tasks from events and recurring backlog")
      let tasks = Store(folder:tmp.appendingPathComponent("today-tasks"))
      try check(tasks.save(recurring) && rows[0].complete(in:tasks)
        && LocalTodayTask.make(tasks.data.entries, on:day, in:c).isEmpty
        && LocalTodayTask.make(tasks.data.entries, on:next, in:c).count == 1,
        "Complete only today's instance and keep the next one")
      try check(!rows[0].complete(in:tasks) && tasks.undoEvent() && tasks.data.entries == [recurring],
        "Reject duplicate completion and undo the detached task")
      recurring.status = .cancelled
      try check(LocalTodayTask.make([recurring], on:day, in:c).isEmpty, "Ignore cancelled tasks")
    }
    do {
      let day = d(2027,3,13)
      let next = d(2027,3,14)
      var entry = Layout.hourlyDraft(day:day, hour:9, in:c)!
      entry.title = "Move"
      entry.notes = "private"
      let repo = Store(folder:tmp.appendingPathComponent("drag"))
      let original = Layout.occurrences(entry, from:day, to:next, in:c)[0]
      let shift = CalendarShift(original, from:day, to:next, minutes:45, in:c)!
      try check(c.component(.hour, from:shift.start) == 9 && c.component(.minute, from:shift.start) == 45
        && shift.end.timeIntervalSince(shift.start) == 3600, "Move in quarter hours across DST without changing duration")
      try check(repo.save(entry) && shift.saveLocal(repo, in:c) == entry.id
        && shift.saveLocal(repo, in:c) == nil && repo.undoEvent() && repo.data.entries == [entry],
        "Drag rejects stale edits and undoes in one step")
      try check(CalendarShift(original, from:day, to:day, in:c) == nil
        && CalendarShift(original, from:day, to:next, minutes:-420, in:c) == nil,
        "No move on same slot or nonexistent DST time")
      entry.frequency = .daily
      try check(repo.save(entry, replacing:original.item), "Prepare drag series")
      let second = Layout.occurrences(entry, from:next, to:d(2027,3,15), in:c)[0]
      let later = CalendarShift(second, from:next, to:next, minutes:15, in:c)!
      try check(later.saveLocal(repo, in:c) != nil && repo.data.entries.count == 2
        && repo.undoEvent() && repo.data.entries == [entry], "Drag detaches only selected occurrence")
      var external = Occurrence(item:Entry(title:"External", notes:"private"), start:day, end:next, externalID:"id")
      external.item.start = day
      external.item.end = next
      let copy = CalendarShift(external, from:day, to:next, in:c)!
      let zone = Dates.calendar(TimeZone(identifier:"Asia/Seoul")!)
      let dates = copy.externalDates(in:zone, view:c)
      try check(dates.0 == Dates.day(2027,3,14,in:zone) && dates.1 == Dates.day(2027,3,16,in:zone),
        "Apple all-day moves keep civil dates and exclusive end")
      try check(copy.saveLocal(repo, in:c) == nil && copy.localItem(in:c).notes.isEmpty
        && copy.localItem(in:c).id != external.item.id, "External drag requires explicit choice and omits notes from copy")
    }
    do {
      let accentURL = tmp.appendingPathComponent("accent")
      try check(PlannerAccent.read(accentURL).hex == PlannerAccent.original, "Missing theme uses original colour")
      try Data("a03Bff".utf8).write(to: accentURL)
      try check(PlannerAccent.read(accentURL).hex == "A03BFF", "Widget and app share only RGB hex")
      try Data("ff0000x".utf8).write(to: accentURL)
      try check(PlannerAccent.read(accentURL).hex == PlannerAccent.original
        && PlannerAccent("-fffff").hex == PlannerAccent.original, "Malformed colour falls back safely")
      for hex in ["000000","FFFFFF","FFCC00","0943F0","FFAABB",PlannerAccent.original] {
        let accent = PlannerAccent(hex)
        try check(accent.color(dark:false).luminance <= 0.135 && accent.color(dark:true).luminance >= 0.40,
          "Accent contrast on light and dark surfaces " + hex)
      }
    }
    do {
      var period = PlannerPeriod.read(Data(), winterLoaded: true)
      try check(period.count == 70 && period.progress(d(2026,12,20), in: c).label == "시작 D−1"
        && period.progress(d(2027,2,28), in: c).label == "오늘까지"
        && period.progress(d(2027,3,1), in: c).fraction == 1, "Inclusive winter period")
      try check(!PlannerPeriod.read(Data(), winterLoaded: false).visible, "No sample period on empty planner")
      period.start = Dates.day(2027,3,13)
      try check(period.count == 1, "Clamp reversed period to one day")
      period.end = Dates.day(2027,3,15)
      period.name = "  봄  "
      period.visible = false
      let saved = try JSONEncoder().encode(period)
      let restored = PlannerPeriod.read(saved, winterLoaded: true)
      try check(restored == period && restored.title == "봄" && restored.count == 3
        && restored.progress(d(2027,3,14), in: c).label == "2일 남음", "Period persistence and DST")
    }
    do {
      let day = d(2027,3,13)
      var a = Layout.rangeDraft(day: day, from: 555, to: 645, in: c)!
      a.title = "Timed"
      let b = Entry(title: "Span", start: day, end: Dates.add(2, to: day, in: c), zone: c.timeZone.identifier)
      let events = [a,b].map { Layout.occurrences($0, from: day, to: d(2027,3,17), in:c)[0] }
      try check(Layout.rangeDraft(day: d(2027,3,14), from: 120, to: 180, in:c) == nil
        && Layout.rangeDraft(day: day, from: 1425, to: 1440, in:c)?.end == d(2027,3,14), "Time selection respects gap and midnight")
      let later = CalendarShift(events[0], from:day, to:day, minutes:30, in:c)!
      try check(later.resizing(.start, in:c)?.end == a.end && later.resizing(.end, in:c)?.start == a.start
        && later.resizing(.end, in:c)?.end == a.end?.addingTimeInterval(1800), "Resize timed edges independently")
      let span = CalendarShift(events[1], from:day, to:d(2027,3,15), in:c)!
      try check(span.resizing(.start, in:c)?.start == b.end && span.resizing(.end, in:c)?.end == d(2027,3,17)
        && CalendarShift(events[1], from:day, to:d(2027,3,16), in:c)?.resizing(.start, in:c) == nil, "Allow one-day span, reject crossed edges")
      let repo = Store(folder: tmp.appendingPathComponent("batches"))
      let seoul = Dates.calendar(TimeZone(identifier:"Asia/Seoul")!)
      let foreign = Layout.occurrences(b, from:Dates.day(2027,3,13,in:seoul), to:Dates.day(2027,3,16,in:seoul), in:seoul)
      try check(Occurrence.translated(foreign, days:0, minutes:0, copy:true, in:seoul)?.first?.start == b.start,
        "Same-day all-day copy preserves the original zone")
      let copies = Occurrence.translated(events, days:1, minutes:15, copy:true, in:c)!
      let moved = Occurrence.translated(events, days:1, minutes:15, copy:false, in:c)!
      try check(repo.batch([], to:[a,b]) && repo.batch([], to:copies) && repo.data.entries.count == 4
        && repo.undoEvent() && repo.data.entries == [a,b], "Duplicate group and undo")
      try check(repo.batch([a,b], to:moved) && moved[0].id == a.id && moved[1].start == d(2027,3,14)
        && repo.undoEvent() && repo.data.entries == [a,b], "Move mixed group and undo")
      var stale = b
      stale.title = "Changed"
      try check(!repo.batch([a,stale], to:[]) && repo.data.entries == [a,b]
        && repo.batch([a,b], to:[]) && repo.data.entries.isEmpty && repo.undoEvent()
        && repo.data.entries == [a,b], "Group trash rejects partial changes and restores together")
      a.frequency = .daily
      let second = Layout.occurrences(a, from:d(2027,3,14), to:d(2027,3,15), in:c)[0]
      let single = Occurrence.translated([second], days:0, minutes:0, copy:true, in:c)![0]
      try check(single.frequency == .none && single.start == second.start && single.id != a.id, "Copy only selected occurrence")
    }
    do {
      let source = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      DTSTART;VALUE=DATE:20270313
      DTEND;VALUE=DATE:20270315
      SUMMARY:봄
       방학
      END:VEVENT
      BEGIN:VEVENT
      DTSTART;TZID=Asia/Seoul:20270313T090000
      DTEND:20270313T010000Z
      SUMMARY:Study
      BEGIN:VALARM
      SUMMARY:Alarm
      END:VALARM
      END:VEVENT
      BEGIN:VEVENT
      DTSTART;VALUE=DATE:20270313
      RRULE:FREQ=DAILY
      END:VEVENT
      END:VCALENDAR
      """
      let load = try CalendarImport(ics: Data(source.replacingOccurrences(of:"\n",with:"\r\n").utf8))
      try check(load.rows.count == 2 && load.skipped == 1 && load.rows[0].title == "봄방학"
        && load.rows[0].end == Dates.day(2027,3,14) && load.rows[1].title == "Study"
        && load.rows[1].end!.timeIntervalSince(load.rows[1].start!) == 3600, "ICS folding, alarm isolation, exclusive dates, TZID and recurrence skip")
      let event = Occurrence(item: load.rows[0], start: Dates.day(2027,3,13), end: Dates.day(2027,3,14), externalID: "fake")
      let snapshot = CalendarImport(events: [event], from: Dates.day(2027,3,14), to: Dates.day(2027,3,16))
      let repo = Store(folder: tmp.appendingPathComponent("import"))
      try check(snapshot.rows.first?.id != event.item.id && snapshot.unique(excluding: load.rows).isEmpty
        && repo.batch([], to: load.rows) && load.unique(excluding: repo.data.entries).isEmpty
        && repo.undoEvent() && repo.data.entries.isEmpty, "Local import is independent, deduplicated and undoable")
    }
    do {
      let day = d(2027,3,13), next = d(2027,3,14)
      let draft = Layout.rangeDraft(day: day, from: 150, to: 240, in: c)!
      let event = Layout.occurrences(draft, from: day, to: next, in: c)[0]
      let end = CalendarShift(event, from: day, to: next, edge: .end, in: c)
      try check(end?.start == event.start && end?.end == next.addingTimeInterval(10800)
        && CalendarShift(event, from: day, to: next, minutes: -90, edge: .end, in: c) == nil,
        "DST end resize validates only the dragged endpoint")
      let row = """
      BEGIN:VEVENT
      DTSTART;VALUE=DATE:20270313
      SUMMARY;ALTREP="https://example.org/":Meeting
      STATUS:TENTATIVE
      END:VEVENT
      """
      let invite = try CalendarImport(ics: Data(row.utf8))
      let cancelled = try CalendarImport(ics: Data(("METHOD:CANCEL\n" + row).utf8))
      let duplicate = try CalendarImport(ics: Data(row.replacingOccurrences(of: "STATUS:", with: "SUMMARY:Bad\nSTATUS:").utf8))
      try check(invite.rows.first?.title == "Meeting" && invite.rows.first?.status == .tentative
        && cancelled.rows.isEmpty && cancelled.skipped == 1 && duplicate.rows.isEmpty,
        "ICS respects quoted parameters, tentative status, cancelled invites and duplicate fields")
    }
    let concurrentStore = Store(folder: tmp.appendingPathComponent("concurrentStore"))
    let editBase = a.entries[0]
    try check(concurrentStore.change { $0 = a }, "Seed concurrent edit check")
    var editedEntry = editBase
    editedEntry.title += " moved"
    try check(concurrentStore.save(editedEntry, replacing: editBase), "Accept unchanged baseline")
    try check(!concurrentStore.save(editBase) && !concurrentStore.save(editBase, replacing: editBase) && !concurrentStore.delete(editBase)
      && concurrentStore.data.entries.contains(editedEntry), "Reject stale overwrite, duplicate create and stale delete")
    try check(concurrentStore.save(a.entries[1], replacing: a.entries[1]), "Allow unrelated edits")
    try check(concurrentStore.delete(editedEntry) && !concurrentStore.save(editBase, replacing: editedEntry)
      && !Store(folder: concurrentStore.folder).data.entries.contains(editedEntry), "No resurrection after delete")
    do {
      let library = Store(folder: tmp.appendingPathComponent("library"))
      var entry = Entry()
      entry.title = "아침 수업"
      entry.notes = "Atlas Seminar"
      entry.start = widgetDay
      entry.end = widgetDay
      let duplicate = entry.duplicate()
      try check(entry.matches("아침") && entry.matches("atlas") && !entry.matches("missing")
        && duplicate.id != entry.id && duplicate.notes == entry.notes, "Search notes and duplicate with fresh ID")
      try check(entry.matches("  seminar   아침 ") && !entry.matches("아침 evening"), "Search all words across title and notes")
      try check(LibraryQuery("학교 atlas").matches(entry, source: "학교 달력") && entry.matches("   "), "Search external source and blank input")
      var todo = entry
      todo.isTask = true
      try check(LibraryScope.events.includesLocal(entry, hidden: false) && !LibraryScope.events.includesLocal(todo, hidden: false)
        && LibraryScope.tasks.includesLocal(todo, hidden: true) && !LibraryScope.tasks.includesLocal(entry, hidden: false), "Separate tasks and calendar entries")
      try check(LibraryScope.hidden.includesLocal(todo, hidden: true) && !LibraryScope.hidden.includesLocal(todo, hidden: false)
        && LibraryScope.all.includesLocal(entry, hidden: true) && !LibraryScope.external.includesLocal(entry, hidden: false), "Hidden and external scopes")
      try check(library.save(entry), "Create local entry")
      var revised = entry
      revised.title += " 수정"
      try check(library.save(revised, replacing: entry) && library.undoEvent() &&
        library.data.entries == [entry], "Undo edit without rolling back other data")
      var goal = Goal()
      goal.title = "Goal"
      goal.metric = .checklist
      goal.steps = [entry.id]
      try check(library.change { a in
        a.goals = [goal]
        a.logs = [WorkLog(seconds: 60, entryID: entry.id)]
      }, "Link entry for trash test")
      try check(library.delete(entry) && library.data.logs.first?.entryID == nil &&
        library.data.entries.isEmpty, "Trash removes active event")
      try check(library.undoEvent() && library.data.entries == [entry], "Undo deletion")
      try check(library.change { $0.clock = ClockState(entryID: entry.id) } &&
        !library.delete(entry) && library.data.clock?.entryID == entry.id, "Keep active timer linked")
      try check(library.change { $0.clock = nil } && library.delete(entry), "Trash after timer ends")
      let reopened = Store(folder: library.folder)
      let deleted = reopened.data.trash!.first!
      try check(reopened.recover(deleted) && reopened.data.goals == [goal] &&
        reopened.data.logs.first?.entryID == entry.id, "Restore trash and references after restart")
      try check(reopened.undoEvent() && reopened.data.entries.isEmpty, "Undo recovery")
      try check(reopened.purge(reopened.data.trash!.first!) && reopened.data.trash?.isEmpty == true &&
        !reopened.recover(deleted), "Purged entries cannot be restored from stale views")
      try check(Store(folder: library.folder).data.entries.isEmpty, "Purge persists on disk")
      let separate = Store(folder: tmp.appendingPathComponent("undo"))
      try check(separate.save(entry) && separate.save(duplicate) && separate.change { $0.entries[1].title = "Phone" } &&
        !separate.undoEvent() && separate.data.entries[1].title == "Phone", "Stale undo does not erase phone edits")
      try check(separate.undoEvent() && separate.data.entries.count == 1 &&
        separate.data.entries.first?.title == "Phone", "Conflict leaves unrelated undo available")
    }
    let s = Store(folder: tmp)
    try check(s.change { $0 = a }, "Commit seed to isolated store")
    try check(Store(folder: tmp).data == a, "Atomic JSON round trip")
    let snapshotFile = tmp.appendingPathComponent("widget-test.json")
    try JSONEncoder().encode(pages).write(to: snapshotFile)
    try check(WidgetMonth.read(snapshotFile) == pages, "Calendar pages round-trip")
    try JSONEncoder().encode(pages + pages).write(to: snapshotFile)
    try check(WidgetMonth.read(snapshotFile).isEmpty, "Excess calendar pages rejected")
    try FileManager.default.removeItem(at: snapshotFile)
    try check(WidgetAgenda.read(nil).isEmpty && WidgetAgenda.read(snapshotFile).isEmpty,
      "No group or missing snapshot falls back to calendar")
    try JSONEncoder().encode([agenda]).write(to: snapshotFile)
    try check(WidgetAgenda.read(snapshotFile) == [agenda], "Valid widget agenda is readable")
    try Data("{".utf8).write(to: snapshotFile)
    try check(WidgetAgenda.read(snapshotFile).isEmpty, "Truncated agenda falls back to calendar")
    try Data(repeating: 32, count: 65537).write(to: snapshotFile)
    try check(WidgetAgenda.read(snapshotFile).isEmpty, "Oversized agenda is refused")
    let duplicateAgenda = WidgetAgenda(day: agenda.day, events: agenda.events, tasks: agenda.events)
    try JSONEncoder().encode([duplicateAgenda]).write(to: snapshotFile)
    try check(WidgetAgenda.read(snapshotFile).isEmpty, "Duplicate widget identifiers are refused")
    let weekIndices = (0..<7).map { PlannerMonth(d(2026, 12, 13 + $0), zone: zone).weekday }
    try check(weekIndices == Array(0..<7), "Widget weekday labels use Sunday 0 through Saturday 6")
    let boundary = Date(timeIntervalSince1970: 0)
    try check(PlannerMonth(boundary, zone: zone).weekday == 3
      && PlannerMonth(boundary, zone: TimeZone(identifier: "Asia/Seoul")!).weekday == 4,
      "Widget weekday follows the same local date as the month grid")
    let leapGrid = PlannerMonth(d(2024, 2, 29), zone: zone)
    try check(leapGrid.cells.count == 42 && leapGrid.cells[4] == 1 && leapGrid.cells[32] == 29,
      "Widget month grid remains aligned at the end of a leap month")
    try check(PlannerMonth(widgetDay, zone: zone).nextDay == d(2027, 3, 15),
      "Widget timeline advances to local midnight over DST")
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
    do {
      let repo = Store(folder: tmp.appendingPathComponent("pomodoro"))
      let start = d(2027, 3, 13)
      let time = { (offset: Double) in start.addingTimeInterval(offset) }
      var project = Project(title: "Study")
      project.estimate = 2
      project.dailyMinutes = 60
      try check(repo.saveProject(project, replacing: nil) && repo.change {
        $0.clock = ClockState(focusMinutes: 25, projectID: project.id, started: start)
      }, "Save daily target and timed focus")
      repo.pauseResume(at: time(600))
      try check(repo.data.clock?.displaySeconds(time(720)) == 900, "Pause freezes countdown")
      repo.pauseResume(at: time(800))
      try check(!repo.beginBreakIfDue(at: time(1699)) && repo.data.clock?.deadline == time(1700)
        && repo.data.clock?.live(from: start, to: time(6000)) == 900, "Resume with remaining focus only")
      try check(repo.beginBreakIfDue(at: time(1750)) && repo.data.clock?.displaySeconds(time(1750)) == 250
        && !repo.beginBreakIfDue(at: time(1800)) && repo.data.logs.map(\.seconds) == [600,900],
        "Late tick saves once at focus deadline")
      let restored = Store(folder: repo.folder)
      try check(restored.data.clock?.phase(time(2500)) == "휴식 완료" && restored.data.clock?.started == nil,
        "Break survives restart and never auto-logs idle time")
      restored.pauseResume(at: time(2600))
      try check(restored.data.clock?.deadline == time(4100) && restored.data.clock?.elapsed == 0,
        "Next interval starts on request")
      var data = restored.data
      Store.flushClock(&data, now:time(9000), in:c)
      try check(data.logs.map(\.seconds) == [600,900,1500], "Stopping after sleep excludes rest")
      data.logs = [WorkLog(date:start, seconds:3600, projectID:project.id)]
      let stats = StudyProgress(data, now:time(7200), in:c)
      try check(stats.forecast(project) == Dates.add(14,to:start,in:c) && stats.saved[start] == 3600,
        "Book forecast includes idle days across DST")
      var event = Entry(title: "Plan", start: start, end: start, zone: c.timeZone.identifier)
      event.estimate = 1.5
      event.frequency = .daily
      data.entries = [event]
      data.logs.append(WorkLog(date:start, seconds:1800, entryID:event.id))
      let plan = WeeklyPlan(data, week:start, in:c)
      try check(plan.occurrences == 2 && plan.planned == 10800 && plan.recorded == 1800,
        "Weekly comparison counts each occurrence and only linked logs")
      project.dailyMinutes = 1500
      try check(!restored.saveProject(project, replacing:restored.data.projects[0]), "Reject impossible daily target")
    }
    var clock = Archive()
    clock.clock = ClockState(started: d(2027, 3, 14))
    Store.flushClock(&clock, now: d(2027, 3, 15).addingTimeInterval(3600), in: c)
    try check(
      clock.logs.map(\.seconds) == [23.0 * 3600, 3600] && clock.clock?.started == nil,
      "Focus accounting splits local days across DST")
    // Use the already recovered writer to verify a paused clock survives a fresh load.
    broken.start(project: nil, entry: nil)
    broken.pauseResume()
    try check(
      Store(folder: tmp).data.clock != nil && Store(folder: tmp).data.clock?.started == nil,
      "Paused clock survives restart")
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
      goal.progress(demo, now: day, in: c).current == 1.5,
      "90 minutes of Jones research gives 50% of a 3 h goal")
    demo.goals = [goal]
    var another = goal
    another.id = UUID()
    demo.goals?.append(another)
    try check(another.progress(demo, now: day, in: c).current == 1.5, "Overlapping goals share focus time")
    demo.logs.append(WorkLog(date: day, seconds: 5400, projectID: jones.id))
    try check(
      goal.progress(demo, now: day, in: c).current == 3,
      "Completing the three-hour goal")
    demo.logs.append(
      WorkLog(date: Dates.add(1, to: day, in: c), seconds: 3600, projectID: jones.id))
    demo.logs.append(WorkLog(date: day, seconds: 3600, projectID: nil))
    try check(
      goal.progress(demo, now: day, in: c).current == 3,
      "Goals ignore other projects and out-of-period sessions")
    demo.clock = ClockState(projectID: jones.id, started: day)
    try check(
      goal.progress(demo, now: day.addingTimeInterval(1800), in: c).current == 3.5,
      "Active time contributes to goal progress")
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
      try Files.decode(Files.encode(demo)) == demo && tasks.progress(demo).current == 1,
      "Undated completed checklist item round-trips")
    demo.entries[demo.entries.count - 1].status = .unscheduled
    try check(
      tasks.progress(demo).current == 0,
      "Unchecking reverses progress")
    let book = demo.projects.firstIndex { $0.title == "Characteristic Classes" }!
    demo.projects[book].done = Set(1...11)
    try check(
      demo.projects[book].fraction == 1,
      "Chapters 7–11 complete the winter goal")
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
    try check(!broken.delete(step) && broken.delete(demo.entries.last!), "Delete only current checklist state")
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
    do {
      let sync = Store(folder: tmp.appendingPathComponent("sync-restore"))
      var project = Project()
      project.title = "Sync"
      project.chapters = 3
      project.target = 3
      try check(sync.saveProject(project, replacing: nil) && sync.change { $0.phone = PhoneHistory() }, "Create sync test project")
      let baseURL = sync.folder.appendingPathComponent("baseline.json")
      try sync.export(baseURL)
      let chapter = PhoneOperation(id: UUID(), action: "chapter", project: project.id, chapter: 1, marked: true)
      let queue = PhoneQueue(pair: sync.data.phone!.pair, operations: [add, chapter, complete])
      try check(sync.change { try PhoneLink.merge(queue, into: &$0) }, "Receive phone chapter and task")
      var draft = project
      draft.notes = "Mac"
      draft.done = [2]
      try check(sync.saveProject(draft, replacing: project) && sync.data.projects[0].done == [1, 2], "Merge independent chapter edits")
      try check(!sync.saveProject(project, replacing: project), "Reject stale project metadata")
      var divergent = try Files.decode(Files.read(baseURL))
      divergent.phone?.receipts[UUID().uuidString] = ""
      try check(rejects { try PhoneLink.reconcile(sync.data, into: &divergent) }, "Reject divergent phone histories")
      var wrongBook = try Files.decode(Files.read(baseURL))
      wrongBook.projects[0].target = 2
      try check(rejects { try PhoneLink.reconcile(sync.data, into: &wrongBook) }, "Reject mismatched chapter range")
      let restarted = Store(folder: sync.folder)
      try restarted.restore(baseURL)
      try check(restarted.data.entries.first?.status == .completed && restarted.data.projects[0].done == [1],
        "Restore replays acknowledged mobile edits in order")
      try check(restarted.change { try PhoneLink.merge(queue, into: &$0) } && restarted.data.entries.count == 1, "No duplicates after restore")
      try check(restarted.delete(restarted.data.entries[0]) && restarted.purge(restarted.data.trash![0]) &&
        rejects { try restarted.restore(baseURL) } && restarted.data.entries.isEmpty,
        "Restoring an older backup cannot resurrect purged phone additions through replay")
      try check(restarted.change { $0.phone?.recent = nil }, "Simulate legacy history")
      let safe = restarted.data
      try check(rejects { try restarted.restore(baseURL) } && Store(folder: restarted.folder).data == safe,
        "Stop destructive restore if a legacy receipt has no replay data")
    }
    let once = phoneData
    phoneData = try Files.decode(Files.encode(phoneData))
    try PhoneLink.merge(edits, into: &phoneData)
    try check(phoneData == once, "Receipts survive disk reload and replay")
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
    // Textbook catalog and backward compatibility (1.2).
    let synthetic = """
      {"version":2,"categories":[
       {"key":"alg-top","ko":"대수적 위상수학","en":"Algebraic Topology"},
       {"key":"linear-algebra","ko":"선형대수","en":"Linear Algebra"}],
      "books":[
       {"id":"synth-top","title":"Synthetic Topology Notes","author":"Tester","edition":"1판",
        "categories":["alg-top"],"scope":"","status":"","notes":"","source":"","stages":[
        {"n":5,"label":"5","title":"Characteristic Classes","why":""},
        {"n":0,"label":"0","title":"Preliminaries","why":""},
        {"n":1,"label":"1","title":"Fundamental Group","why":""},
        {"n":2,"label":"2","title":"Covering Spaces","why":""},
        {"n":3,"label":"3","title":"Homology","why":""},
        {"n":4,"label":"4","title":"Cohomology","why":""}]},
       {"id":"synth-la","title":"선형대수 연습","author":"김테스트","edition":"","categories":["linear-algebra"],
        "stages":[{"n":1,"label":"1","title":"Vector Spaces","why":""},
        {"n":2,"label":"2","title":"Determinants","why":""}]},
       {"id":"synth-empty","title":"Unscored Book","author":"Nobody","edition":"","categories":["alg-top"],
        "stages":[]}]}
      """
    let catalog = try Catalog.decode(Data(synthetic.utf8))
    let topo = catalog.book("synth-top")!
    try check(
      catalog.books.count == 3 && topo.ordered.map(\.label) == ["0", "1", "2", "3", "4", "5"]
        && catalog.category("alg-top")?.en == "Algebraic Topology",
      "Catalog decodes and orders stages from chapter 0")
    try check(
      rejects { _ = try Catalog.decode(Data(synthetic.replacingOccurrences(of: "\"version\":2", with: "\"version\":1").utf8)) },
      "Catalog rejects old versions")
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
      bundled.books.contains(where: \.hasChapters)
        && bundled.books.allSatisfy { b in
          b.categories.allSatisfy(keys.contains)
            && bundled.search(b.title).contains { $0.book.id == b.id }
        }, "Bundled catalog decodes with valid fields and every book is findable")
    var linked = Project()
    try linked.link(topo, catalogVersion: catalog.version)
    try linked.plan(from: 4, through: 6, finished: true)
    try check(
      linked.title == "Synthetic Topology Notes" && linked.chapters == 6 && linked.baseline == 3
        && linked.target == 6 && linked.done == [1, 2, 3]
        && linked.chapterName(1) == "0. Preliminaries"
        && linked.book?.chapters[5].title == "Characteristic Classes",
      "Linking a book sets chapters, titles, goal range and cleared history")
    do {
      let focus = Store(folder: tmp.appendingPathComponent("book-focus"))
      try check(focus.saveProject(linked, replacing: nil), "Add textbook to shelf")
      focus.start(project: linked.id, entry: nil)
      let session = focus.data.clock
      focus.start(project: nil, entry: nil)
      try check(session?.studyBook?.id == topo.id && focus.data.clock == session,
        "Book timer starts with title and rejects simultaneous focus")
      let midnight = d(2027,3,15)
      var snapshot = focus.data
      snapshot.clock?.started = midnight.addingTimeInterval(-120)
      Store.flushClock(&snapshot, now:midnight.addingTimeInterval(90), in:c)
      try check(snapshot.logs.count == 2 && snapshot.logs.allSatisfy { $0.studyBook?.title == topo.title }
        && snapshot.studyToday(at:midnight, in:c)[linked.id] == 90,
        "Split book study at midnight and total only today's saved time")
      snapshot.projects[0].book?.id = "replacement"
      try check(snapshot.studyToday(at:midnight, in:c)[linked.id] == nil &&
        (try Files.decode(Files.encode(snapshot))).logs == snapshot.logs,
        "Relinking keeps old book records out of the new book total")
      let syncID = UUID()
      let operation = PhoneOperation(id: UUID(), action: "focus", project: linked.id,
        seconds: 60, time: midnight.timeIntervalSince1970)
      var mobile = focus.data
      mobile.phone = PhoneHistory(pair: syncID)
      try PhoneLink.merge(PhoneQueue(pair:syncID, operations:[operation]), into:&mobile)
      try check(mobile.studyToday(at:midnight, in:c)[linked.id] == 60,
        "Incoming mobile focus uses the linked book")
      focus.pauseResume()
      try check(focus.data.clock?.started == nil && focus.data.clock?.studyBook == session?.studyBook,
        "Pausing retains the selected book")
      focus.pauseResume()
      focus.stop()
      let records = Store(folder:focus.folder).data
      try check(records.clock == nil && !records.logs.isEmpty &&
        records.logs.allSatisfy { $0.projectID == linked.id && $0.studyBook?.id == topo.id },
        "Finish after resume retains textbook and project on disk")
    }
    var study = Archive()
    var plain = Project()
    plain.title = "Unlinked notes"
    plain.chapters = 10
    plain.target = 10
    plain.done = [1]
    linked.done.insert(4)
    study.projects = [linked, plain]
    try check(
      linked.fraction == 1.0 / 3 && plain.fraction == 0.1,
      "Only chapters in the goal range advance progress")
    study.projects[0].done.formUnion([5, 6])
    try check(
      study.projects[0].fraction == 1,
      "Finishing a catalog goal range completes the project goal")
    let changed = try Catalog.decode(Data(synthetic.replacingOccurrences(of: "Homology", with: "New title").utf8))
    var relinked = study.projects[0]
    try relinked.link(changed.book("synth-top")!, catalogVersion: 3)
    let saved = String(decoding: try Files.encode(study), as: UTF8.self)
    let legacyChapters = saved.replacingOccurrences(of: "\"label\":", with: "\"xp\":25,\"label\":")
    let restored = try Files.decode(Data(legacyChapters.utf8))
    try check(legacyChapters != saved && !saved.contains("\"xp\"") && restored == study,
      "Legacy chapter scores are ignored while progress is preserved")
    try check(
      relinked == study.projects[0] && restored == study,
      "Linked chapters survive catalog changes, relinking and disk round trip")
    let grown = synthetic.replacingOccurrences(
      of: "{\"n\":0,", with: "{\"n\":6,\"label\":\"6\",\"title\":\"Bundles\"},{\"n\":0,"
    )
    var regrown = study.projects[0]
    try regrown.link(try Catalog.decode(Data(grown.utf8)).book("synth-top")!, catalogVersion: 3)
    try check(
      regrown.chapters == 7 && regrown.done == relinked.done
        && regrown.chapterName(7) == "6. Bundles",
      "Re-linking a grown book keeps completed chapters")
    var tooShort = plain
    tooShort.done = [9]
    try check(
      rejects { try tooShort.link(catalog.book("synth-la")!, catalogVersion: 2) }
        && tooShort.book == nil && tooShort.chapters == 10
        && rejects { try tooShort.link(catalog.book("synth-empty")!, catalogVersion: 2) },
      "Linking refuses books without chapters and never drops completed chapters")
    var tampered = study
    tampered.projects[0].book?.chapters.removeLast()
    try check(
      rejects { _ = try Files.encode(tampered) },
      "Reject inconsistent chapter counts")
    let oldJSON = """
      {"version":3,"entries":[],"logs":[],"winterLoaded":false,"projects":[{"id":"6F1C2E52-7A86-4A55-9D3C-0F4B8C1A2B3C",
      "title":"옛 교재","kind":"Study","goal":"","notes":"","chapters":10,"baseline":2,"target":5,"done":[1,2,3,4],
      "estimate":0,"weekly":0,"progress":"","weeklyGoal":"","questions":"","ideas":"","stage":"Exploring",
      "paper":"Not started"}]}
      """
    let old = try Files.decode(Data(oldJSON.utf8))
    let reencoded = String(decoding: try Files.encode(old), as: UTF8.self)
    try check(
      old.projects[0].book == nil && old.projects[0].done == [1, 2, 3, 4] && !reencoded.contains("\"book\""),
      "Planner JSON from 1.1 retains chapter progress")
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
        {"n":1,"label":"1","title":"Numbers"},{"n":2,"label":"2","title":"Limits"}]},
       {"id":"a2","title":"Second Analysis","author":"B","categories":["basic-analysis"],"stages":[
        {"n":1,"label":"1","title":"Series"},{"n":2,"label":"2","title":"Integrals"}]},
       {"id":"a3","title":"Light Analysis","author":"C","categories":["basic-analysis"],"stages":[
        {"n":1,"label":"1","title":"Sets"}]},
       {"id":"la","title":"선형대수와 군","author":"D","categories":["linear-algebra","group-theory"],"stages":[
        {"n":1,"label":"1","title":"벡터공간"},{"n":2,"label":"2","title":"군"}]},
       {"id":"top","title":"Topology Tower","author":"E","categories":["alg-top","diff-geom"],"stages":[
        {"n":1,"label":"1","title":"Spaces"},{"n":2,"label":"2","title":"Bundles"}]},
       {"id":"ruin","title":"Unscored Ruin","author":"F","categories":["basic-analysis"],"stages":[]},
       {"id":"trop","title":"Tropical Notes","author":"G","categories":["tropical"],"stages":[
        {"n":1,"label":"1","title":"Tropical Semirings"}]}],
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
      empty.regions.count == 7 && empty.books.values.allSatisfy { $0.status == .unexplored }
        && analysis.members == ["a1", "a2", "a3", "ruin"] && analysis.withChapters == 3 && analysis.progress == 0
        && !analysis.suggestedByRoad && analysis.suggestions == ["a3", "a1", "a2"]
        && empty.region("tropical")?.area == "other",
      "Empty planner: all unexplored, fallback suggestions skip unmet prerequisites")
    try check(
      empty.region("linear-algebra")!.members == ["la"] && empty.region("group-theory")!.members == ["la"]
        && empty.region("linear-algebra")!.settled == ["la"] && empty.region("group-theory")!.settled.isEmpty,
      "A book counts in every field but settles only in its primary field")
    let ruin = empty.books["ruin"]!
    try check(
      !ruin.hasChapters && !empty.regions.contains { $0.suggestions.contains("ruin") },
      "Books without chapters are never suggested")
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
    let la = atlas.books["la"]!
    try check(
      atlas.books["a1"]!.status == .cleared && atlas.books["a1"]!.next == nil
        && la.status == .inProgress && la.next == AtlasStage(n: 2, name: "2. 군")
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
      strayAtlas.books["synth-top"]?.inCatalog == false
        && strayAtlas.region("alg-top")!.settled == ["top", "synth-top"]
        && strayAtlas.books["la"]!.status == .cleared && strayAtlas.books["retired-book"] != nil,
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
    try check(
      phoneBook?.book?.id == "synth-top" && phoneBook?.baseline == 1 && phoneBook?.target == 4
        && phoneBook?.done == [1, 2],
      "Phone links a catalog book; a chapter completed twice counts once")
    try PhoneLink.merge(linkQueue, into: &linkData, catalog: changed)
    let macSide = linkData.projects.firstIndex { $0.id == linkOp.id }!
    do {
      var other = linkData
      let stale = PhoneOperation(id: UUID(), action: "chapter", project: linkOp.id, chapter: 3, marked: true, book: "different")
      let blank = PhoneOperation(id: UUID(), action: "focus", project: linkOp.id, seconds: 60, time: 1800000000, book: "")
      let match = PhoneOperation(id: UUID(), action: "focus", project: linkOp.id, seconds: 90, time: 1800000000, book: "synth-top")
      try PhoneLink.merge(PhoneQueue(pair: pair, operations: [stale, blank, match]), into: &other)
      try check(other.projects == linkData.projects && other.logs.count == linkData.logs.count + 1
        && other.logs.last?.id == match.id
        && [stale, blank].allSatisfy { !(other.phone?.receipts[$0.id.uuidString] ?? "").isEmpty },
        "Offline edits require the original textbook, including unlinked projects")
    }
    linkData.projects[macSide].done.insert(3)
    let both = PhoneOperation(id: UUID(), action: "chapter", project: linkOp.id, chapter: 3, marked: true)
    try PhoneLink.merge(PhoneQueue(pair: pair, operations: [both]), into: &linkData, catalog: catalog)
    try PhoneLink.merge(PhoneQueue(pair: pair, operations: [both]), into: &linkData, catalog: catalog)
    try check(
      linkData.projects.filter { $0.id == linkOp.id }.count == 1
        && linkData.projects[macSide].done == [1, 2, 3],
      "Repeated edits preserve a single completion per chapter")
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
      afterLegacy.done.contains(4) && afterLegacy.book == phoneBook?.book,
      "Edits from the 1.1 phone page keep the linked textbook")
    phoneData = linkData
    // Mobile fixture: one cleared book with a road leading on, and one book in progress.
    if let road = bundled.usableRoads.first(where: { $0.kind != "bridge" && bundled.book($0.from)!.hasChapters }),
      let other = bundled.books.first(where: { $0.hasChapters && $0.id != road.from && $0.id != road.to && $0.stages.count > 2 })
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
      if let path = ProcessInfo.processInfo.environment["PLANNER_ATLAS_FIXTURE"] {
        var regionRows: [[String: Any]] = []
        for r in map.regions {
          regionRows.append([
            "key": r.key, "members": r.members, "settled": r.settled, "inProgress": r.inProgress,
            "cleared": r.cleared, "unexplored": r.unexplored, "withChapters": r.withChapters,
            "progress": (r.progress * 10000).rounded() / 10000, "suggestions": r.suggestions,
            "suggestedByRoad": r.suggestedByRoad, "era": r.era?.key ?? "",
            "frame": [r.frame.x, r.frame.y, r.frame.w, r.frame.h],
          ])
        }
        var bookRows: [String: Any] = [:]
        for (id, b) in map.books {
          bookRows[id] = [b.x, b.y, b.status.rawValue, b.done, b.next?.name ?? ""] as [Any]
        }
        let atlasFixture: [String: Any] = [
          "width": map.width, "height": map.height,
          "regions": regionRows, "books": bookRows,
          "ahead": map.roads.filter(\.ahead).map { $0.from + ">" + $0.to },
        ]
        try JSONSerialization.data(withJSONObject: atlasFixture, options: [.sortedKeys])
          .write(to: URL(fileURLWithPath: path))
      }
    }
    do {
      var live = Archive()
      live.phone = PhoneHistory()
      var project = Project()
      let token = UUID()
      project.title = "Notes"; project.mobileNotesID = token
      live.projects = [project]
      var prior = live
      let key = live.phone!.pair
      var edits: [PhoneOperation] = []
      var previous = ""
      for i in 0..<16 {
        let value = String(repeating: "a", count: 95000) + String(i)
        let body: [String: Any] = ["token": token.uuidString, "prior": ["", previous], "values": ["", value]]
        let data = try JSONSerialization.data(withJSONObject: body)
        edits.append(PhoneOperation(id: UUID(), action: "sharedNotes", item: project.id, payload: String(decoding: data, as: UTF8.self)))
        previous = value
      }
      try PhoneLink.merge(PhoneQueue(pair: key, operations: edits), into: &live)
      try check(live.phone!.receipts.count == 16 && live.projects[0].notes == previous, "Keep newest shared note and every receipt")
      try check(try Files.encode(live).count < 3 * 1024 * 1024, "Bound note replay storage")
      try check(rejects { try PhoneLink.reconcile(live, into: &prior) }, "Reject incomplete note replay")
    }
    let output = try PhoneLink.snapshot(phoneData, now: d(2027,1,15))
    let projection = try JSONSerialization.jsonObject(with: output) as! [String:Any]
    try check(projection["pair"] as? String == pair.uuidString && projection["xp"] == nil && projection["level"] == nil && projection["logs"] == nil && projection["clock"] == nil, "Projection contains receipts and excludes raw focus history")
    let dataText = String(decoding: output, as: UTF8.self)
    try check(!dataText.contains("research-private-test"), "Private research notes excluded from snapshot")
    let rows = projection["projects"] as! [[String: Any]]
    let linkedRow = rows.first { $0["id"] as? String == linkOp.id.uuidString }
    let plainRow = rows.first { $0["id"] as? String == mobileBook.id.uuidString }
    try check(
      (linkedRow?["chapterTitles"] as? [String])?.first == "Preliminaries"
        && linkedRow?["chapterXP"] == nil
        && linkedRow?["done"] as? [Int] == [1, 2, 3, 4] && plainRow?["book"] == nil
        && plainRow?["done"] != nil,
      "Snapshot adds chapter titles for linked books only")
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
