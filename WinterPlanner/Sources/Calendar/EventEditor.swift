import SwiftUI

struct EventEditor: View {
  @EnvironmentObject var apple: AppleCalendar
  @EnvironmentObject var store: Store
  @LocalState var e: Entry
  let original: Entry?
  let finish: () -> Void
  var occurrence: Occurrence? = nil
  var openSeries: (() -> Void)? = nil
  @LocalState private var restoreDay: Date?
  @LocalState private var switching = false
  @LocalState private var deleting = false
  @LocalState private var error = ""
  var exists: Bool { original != nil }
  var c: Calendar { Dates.calendar(TimeZone(identifier: e.zone) ?? .current) }
  func dateBinding(_ path: WritableKeyPath<Entry, Date?>) -> Binding<Date> {
    Binding(
      get: { e[keyPath: path] ?? Date() },
      set: { d in
        if path == \Entry.start, let a = e.start, let b = e.end {
          e.end = e.allDay ? Dates.add(Dates.days(a, b, in: c), to: d, in: c)
            : d.addingTimeInterval(b.timeIntervalSince(a))
        }
        e[keyPath: path] = d
      })
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let openSeries {
        HStack {
          sectionTitle("이번 회차만")
          Spacer()
          Button("반복 전체 편집…") { switching = true }
            .confirmationDialog("현재 회차의 변경 사항을 버리고 반복 전체를 편집할까요?",
              isPresented: $switching, titleVisibility: .visible) {
              Button("전체 편집으로 전환", action: openSeries)
            }
        }.padding(20)
      } else {
        HStack {
          sectionTitle(e.isTask == true ? "할 일" : (exists ? "일정 편집" : "새 일정"))
          Spacer()
          if e.start != nil { SaveTemplateButton(entry: e) }
        }.padding(20)
      }
      Form {
        if occurrence != nil {
          Text("저장하면 이번 회차가 독립 일정으로 분리됩니다. 전체 편집으로 전환하면 저장하지 않은 변경은 사라집니다.")
        }
        TextField("제목", text: $e.title)
        if e.start != nil && e.frequency == .none {
          Toggle("오늘 화면에 D-Day 표시", isOn: Binding(
            get: { e.countdown == true }, set: { e.countdown = $0 ? true : nil }))
        }
        Toggle("Track as a reminder", isOn: Binding(
          get: { e.isTask == true }, set: { e.isTask = $0 ? true : nil }))
        TextField("Notes", text: $e.notes, axis: .vertical).lineLimit(2...5)
        if e.isTask == true && e.status != .completed && e.status != .cancelled {
          Toggle("Schedule on calendar", isOn: Binding(
            get: { e.status != .unscheduled },
            set: { e.status = $0 ? .confirmed : .unscheduled }))
        }
        menu("Status", $e.status).onChange(of: e.status) { _, s in
          if s == .unscheduled {
            e.start = nil
            e.end = nil
            e.frequency = .none
            e.repeatUntil = nil
            e.reminder = nil
          } else if e.start == nil && [Status.tentative, .confirmed].contains(s) {
            e.start = c.startOfDay(for: Date())
            e.end = e.start
            e.allDay = true
          }
        }
        if e.start != nil && e.status != .unscheduled {
          Toggle("All day", isOn: $e.allDay).onChange(of: e.allDay) { _, v in
            if let a = e.start, let b = e.end {
              if v {
                e.start = c.startOfDay(for: a)
                e.end = c.startOfDay(for: max(a, b.addingTimeInterval(-0.001)))
              } else if b <= a {
                e.end = a.addingTimeInterval(3600)
              } else {
                // All-day dates include the last day. Timed intervals end exclusively.
                e.end = Dates.add(1, to: c.startOfDay(for: b), in: c)
              }
            }
          }
          DatePicker(
            "Start", selection: dateBinding(\.start),
            displayedComponents: e.allDay ? [.date] : [.date, .hourAndMinute])
          DatePicker(
            "End", selection: dateBinding(\.end),
            displayedComponents: e.allDay ? [.date] : [.date, .hourAndMinute])
          if !e.allDay { LabeledContent("Time zone", value: e.zone) }
          if occurrence == nil { menu("Repeat", $e.frequency) }
          if e.frequency != .none {
            Toggle(
              "End repeat on a date",
              isOn: Binding(
                get: { e.repeatUntil != nil }, set: { e.repeatUntil = $0 ? e.end : nil }))
            if e.repeatUntil != nil {
              DatePicker(
                "Repeat until", selection: dateBinding(\.repeatUntil), displayedComponents: .date)
            }
            if let days = e.excludedDays, !days.isEmpty {
              Picker("제외된 날짜 복원", selection: $restoreDay) {
                Text("날짜 선택").tag(nil as Date?)
                ForEach(days.sorted(), id: \.self) { day in
                  Text(day, style: .date).tag(Optional(day))
                }
              }
              if let restoreDay {
                Button("선택한 날짜 복원") {
                  e.excludedDays?.remove(restoreDay)
                  self.restoreDay = nil
                }
              }
              Text("제외 날짜는 반복 규칙을 바꿔도 유지됩니다. 복원해도 분리한 일정은 남습니다.")
            }
            Text("이 화면의 수정은 반복 전체에 적용됩니다.").font(.caption)
              .foregroundStyle(.secondary)
          }
          Picker("Reminder", selection: $e.reminder) {
            Text("None").tag(nil as Int?)
            ForEach([0, 5, 15, 30, 60, 1440], id: \.self) { n in
              Text(n == 0 ? "At start" : "\(n) minutes before").tag(Optional(n))
            }
          }
        }
        menu("Category", $e.category)
        HStack {
          ColorPicker(
            "Event color",
            selection: Binding(
              get: {
                Color(hex: e.color ?? store.data.palette?[e.category.rawValue] ?? e.category.hex)
              }, set: { e.color = rgb($0) }), supportsOpacity: false)
          if e.color != nil { Button("Use category") { e.color = nil } }
        }
        menu("Priority", $e.priority)
        Picker("Project", selection: $e.projectID) {
          Text("None").tag(nil as UUID?)
          ForEach(store.data.projects) { p in Text(p.title).tag(Optional(p.id)) }
        }
        TextField("Estimated hours", value: $e.estimate, format: .number)
        LabeledContent(
          "Logged time",
          value: duration(
            store.data.logs.filter { $0.entryID == e.id }.reduce(0) { $0 + $1.seconds }))
      }.formStyle(.grouped).environment(\.timeZone, c.timeZone)
      if !e.allDay {
        OverlapNotice(draft: $e, original: occurrence)
          .environment(\.timeZone, c.timeZone)
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red).padding(.horizontal) }
      Divider()
      HStack {
        if occurrence != nil {
          Button("이번 회차 삭제…", role: .destructive) { deleting = true }
        }
        if let original {
          if original.start != nil {
            let hidden = apple.hiddenLocal.contains(original.id)
            Button(hidden ? "다시 표시" : (original.frequency == .none ? "숨기기" : "반복 전체 숨기기")) {
              apple.setLocalHidden(original.id, !hidden)
              finish()
            }.disabled(e != original).help("이 Mac의 달력에서만 숨깁니다. 변경 사항을 먼저 저장하세요.")
          }
          Button("삭제…", role: .destructive) { deleting = true }
        }
        Spacer()
        Button("Cancel") { finish() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          if e.frequency == .none { e.repeatUntil = nil; e.excludedDays = nil }
          if e.start == nil || e.frequency != .none { e.countdown = nil }
          if e.allDay {
            e.start = e.start.map(c.startOfDay)
            e.end = e.end.map(c.startOfDay)
          }
          let saved = occurrence.map { store.changeOccurrence($0, to: e) }
            ?? store.save(e, replacing: original)
          if saved {
            finish()
          } else {
            error = store.message ?? "Save failed"
            store.message = nil
          }
        }.keyboardShortcut(.defaultAction).disabled(
          e.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding()
    }.frame(width: 520, height: 600)
      .confirmationDialog(occurrence == nil ? "이 일정과 반복 전체를 휴지통으로 옮길까요?" :
        "이번 회차만 제외할까요? 반복 전체 편집에서 복원할 수 있습니다.", isPresented: $deleting, titleVisibility: .visible) {
        Button(occurrence == nil ? "휴지통으로 이동" : "이번 회차 삭제", role: .destructive) {
          if let occurrence, store.changeOccurrence(occurrence, to: nil) {
            finish()
          } else if let original, store.delete(original) {
            apple.setLocalHidden(original.id, false)
            finish()
          } else {
            error = store.message ?? "Delete failed"
            store.message = nil
          }
        }
      }
  }
}
private struct OverlapNotice: View {
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var apple: AppleCalendar
  @Binding var draft: Entry
  let original: Occurrence?

  @LocalState private var showing = false
  @LocalState private var change: (before: DateInterval, after: DateInterval)?

  private func setTime(_ slot: DateInterval) {
    var updated = draft
    updated.start = slot.start
    updated.end = slot.end
    draft = updated
  }

  var body: some View {
    let hits = ScheduleOverlap.conflicts(for: draft, replacing: original,
      entries: apple.visible(store.data.entries), external: apple.events)
    if let change, draft.start == change.after.start, draft.end == change.after.end,
       draft.frequency == .none {
      HStack {
        Label("추천 시간 적용", systemImage: "clock")
        Text(change.after.start, style: .time)
        Text("–")
        Text(change.after.end, style: .time)
        Spacer()
        Button("이전 시간으로") {
          self.change = nil
          setTime(change.before)
        }
      }.font(.callout).padding(.horizontal).padding(.vertical, 4)
    }
    if let first = hits.first {
      Button { showing = true } label: {
        HStack {
          Label("겹침 \(hits.count)건", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange).fixedSize()
          Text(first.time, format: .dateTime.month().day().hour().minute()).fixedSize()
          Text(first.title).lineLimit(1)
          Spacer(minLength: 0)
          Image(systemName: "chevron.right")
        }.font(.callout).contentShape(Rectangle())
      }.buttonStyle(.plain).help("겹치는 일정 확인")
        .padding(.horizontal).padding(.vertical, 6)
        .popover(isPresented: $showing) {
          VStack(alignment: .leading, spacing: 10) {
            Text("겹치는 일정 · \(hits.count)건").font(.headline)
            if draft.frequency != .none {
              Text("오늘과 시작일 중 늦은 날부터 \(ScheduleOverlap.horizon)일간 일정별 첫 겹침을 표시합니다.")
                .font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(hits.indices, id: \.self) { index in
                  Text(hits[index].title).lineLimit(2)
                  Text(hits[index].time, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
                  Divider()
                }
              }
            }.frame(height: min(240, CGFloat(hits.count) * 65))
            if draft.frequency == .none {
              AlternativeTimes(draft: draft, original: original) { slot in
                guard let start = draft.start, let end = draft.end, end > start else { return }
                showing = false
                change = (DateInterval(start: start, end: end), slot)
                setTime(slot)
              }
            }
            Text("외부 일정은 불러온 범위만 확인합니다. 겹쳐도 저장할 수 있습니다.")
              .font(.caption).foregroundStyle(.secondary)
          }.frame(width: 320).padding()
        }
    } else if draft.frequency != .none {
      Text("반복 일정은 \(ScheduleOverlap.horizon)일간, 외부 일정은 불러온 범위에서만 겹침을 확인합니다.")
        .font(.caption).foregroundStyle(.secondary).padding(.horizontal).padding(.vertical, 4)
    }
  }
}

private struct AlternativeTimes: View {
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var apple: AppleCalendar
  let draft: Entry
  let original: Occurrence?
  let choose: (DateInterval) -> Void
  @LocalState private var stale = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("같은 날 빈 시간").font(.headline)
      Text("08:00–23:00 · 선택한 시간은 저장 전에 되돌릴 수 있습니다.")
        .font(.caption).foregroundStyle(.secondary)
      if apple.loading {
        ProgressView("외부 일정 확인 중…").controlSize(.small)
      } else {
        if stale {
          Text("추천 시간이 변경되었습니다. 다시 선택하세요.").font(.caption).foregroundStyle(.orange)
        }
        TimelineView(.everyMinute) { _ in
          let slots = ScheduleOverlap.alternatives(for: draft, replacing: original,
            entries: apple.visible(store.data.entries), external: apple.events)
          if slots.isEmpty {
            Text("일정 길이에 맞는 남은 시간이 없습니다.").font(.callout).foregroundStyle(.secondary)
          } else {
            VStack(spacing: 5) {
              ForEach(slots, id: \.start) { slot in
                Button {
                  // Recheck after a sync or a minute boundary while the popover was open.
                  let current = ScheduleOverlap.alternatives(for: draft, replacing: original,
                    entries: apple.visible(store.data.entries), external: apple.events)
                  if !apple.loading && current.contains(slot) { choose(slot) } else { stale = true }
                } label: {
                  HStack {
                    Text(slot.start, style: .time)
                    Text("–")
                    Text(slot.end, style: .time)
                    Spacer()
                    Text("적용")
                  }.monospacedDigit().frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(.bordered)
              }
            }
          }
        }
      }
    }
  }
}

func rgb(_ color: Color) -> String {
  guard let c = NSColor(color).usingColorSpace(.sRGB) else { return "44885F" }
  return String(
    format: "%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)),
    Int(round(c.blueComponent * 255)))
}
