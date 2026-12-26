import SwiftUI

func stopwatch(_ value: Double) -> String {
  let seconds = max(0, Int(value))
  return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
}

struct FocusView: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  var motion = PlannerMotion()
  @LocalState private var project: UUID?
  @LocalState private var entry: UUID?
  @LocalState private var advanced = false
  @AppStorage("focusIntervalMinutes") private var interval = 0
  private var focusMinutes: Int? { [25, 50].contains(interval) ? interval : nil }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        sectionTitle("Focus")
        FocusGoal().padding(.leading, 12)
        if store.data.clock == nil {
          Picker("집중 방식", selection: $interval) {
            Text("일반 타이머").tag(0)
            Text("25분 집중 · 5분 휴식").tag(25)
            Text("50분 집중 · 10분 휴식").tag(50)
          }.labelsHidden().frame(width: 166).help("뽀모도로는 집중 후 자동 휴식합니다.")
        }
        Spacer()
        Button("기록 추가") {
          nav.present(.newLog(WorkLog(seconds: 1800, projectID: project, entryID: entry)))
        }
        Menu {
          Button("교재 검색…") { nav.present(.textbook) }
          Button("직접 입력…") { nav.present(.newProject(Project())) }
        } label: { Label("책 추가", systemImage: "plus") }.fixedSize()
      }
      if let clock = store.data.clock {
        timer(clock).transition(motion.reveal)
      } else {
        DisclosureGroup("일정·연구·자유 집중", isExpanded: $advanced) {
          HStack {
            ProjectPicker(selected: $project)
            Picker("일정", selection: $entry) {
              Text("선택 안 함").tag(nil as UUID?)
              ForEach(store.data.entries.filter { project == nil || $0.projectID == project }) {
                Text($0.title).tag(Optional($0.id))
              }
            }
            Button("집중 시작") {
              let id = store.data.entries.first { $0.id == entry }?.projectID ?? project
              store.start(project: id, entry: entry, focusMinutes: focusMinutes)
            }
          }.onChange(of: project) { _, _ in entry = nil }
        }
      }
      HStack(alignment: .top, spacing: 18) {
        TimelineView(.everyMinute) { tick in
          shelf(store.data.studyToday(at: tick.date))
        }.frame(maxWidth: .infinity)
        Divider()
        history.frame(minWidth: 220, idealWidth: 270, maxWidth: 300)
      }
    }.padding(20)
      .animation(motion.settle, value: store.data.clock != nil)
      .animation(motion.quick, value: advanced)
  }

  private func timer(_ clock: ClockState) -> some View {
    let title = clock.studyBook?.title
      ?? store.data.projects.first { $0.id == clock.projectID }?.title ?? "자유 집중"
    return HStack(spacing: 18) {
      VStack(alignment: .leading, spacing: 4) {
        TimelineView(.periodic(from: .now, by: clock.restUntil == nil ? 60 : 1)) { tick in
          Label(clock.phase(tick.date), systemImage: clock.restUntil != nil ? "cup.and.saucer.fill" :
            (clock.started == nil ? "pause.circle.fill" : "timer"))
            .font(.caption.weight(.semibold)).foregroundStyle(accent)
        }
        Text(title).font(.title3.weight(.semibold)).lineLimit(2).help(title)
        if let item = store.data.entries.first(where: { $0.id == clock.entryID }) {
          Text(item.title).lineLimit(1).foregroundStyle(.secondary)
        }
      }
      Spacer()
      TimelineView(.periodic(from: .now, by: 1)) { tick in
        let seconds = clock.displaySeconds(tick.date)
        Text(stopwatch(seconds)).rollingNumber(seconds.rounded(.down))
          .font(.system(size: 42, weight: .medium, design: .rounded)).monospacedDigit().fixedSize()
      }
      Button(clock.restUntil != nil ? "다음 집중 시작" : (clock.started == nil ? "계속" : "일시정지")) { store.pauseResume() }
      Button("종료 및 저장") { store.stop() }.plannerPrimary()
    }.padding(18).plannerGlass(radius: 20)
  }

  private func shelf(_ totals: [UUID: Double]) -> some View {
    let books = store.data.projects.filter { $0.kind == .study }
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("내 책장").font(.headline)
        Spacer()
        Text("책 제목을 눌러 목표 설정").font(.caption).foregroundStyle(.secondary)
      }
      if books.isEmpty {
        ContentUnavailableView {
          Label("첫 책을 추가해 보세요", systemImage: "books.vertical")
        } description: {
          Text("교재를 선택하면 책별로 시간을 측정할 수 있어요.")
        } actions: {
          Button("교재 검색") { nav.present(.textbook) }
          Button("직접 입력") { nav.present(.newProject(Project())) }
        }
      } else {
        ScrollView {
          LazyVStack(spacing: 10) {
            ForEach(books) { p in
              bookRow(p, seconds: totals[p.id] ?? 0)
            }
          }.padding(2)
        }
      }
    }
  }

  private func bookRow(_ p: Project, seconds: Double) -> some View {
    let active = store.data.clock?.projectID == p.id && store.data.clock?.studyBook?.id == p.book?.id
    let title = p.book?.title ?? p.title
    return HStack(spacing: 12) {
      Image(systemName: active ? "book.fill" : "book.closed.fill").font(.title2)
        .contentTransition(motion.enabled ? .symbolEffect(.replace) : .identity).foregroundStyle(accent)
        .frame(width: 38, height: 48).background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
      VStack(alignment: .leading, spacing: 5) {
        Button { nav.present(.project(p)) } label: {
          Text(title).font(.headline).lineLimit(2)
        }.buttonStyle(.plain).help(title + " · 공부 목표 및 책 정보 편집")
        if p.title != title { Text(p.title).font(.caption).lineLimit(1) }
        if p.tracksChapters != false && p.book != nil {
          Text(p.chapterName(p.currentChapter)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      Spacer(minLength: 0)
      VStack(alignment: .trailing) {
        Text((p.dailyMinutes ?? 0) > 0 ? "목표 \(p.dailyMinutes ?? 0)분" : "오늘 기록")
          .font(.caption).foregroundStyle(.secondary)
        TimelineView(.periodic(from: .now, by: active ? 1 : 60)) { tick in
          let day = Dates.local.startOfDay(for: tick.date)
          let live = active ? store.data.clock?.live(from: day, to: tick.date) : nil
          let total = seconds + (live ?? 0)
          VStack(alignment: .trailing, spacing: 4) {
            Text(stopwatch(total)).monospacedDigit().rollingNumber(total.rounded(.down))
            if let minutes = p.dailyMinutes, minutes > 0 {
              ProgressView(value: min(1, total / Double(minutes * 60)))
                .progressViewStyle(PlannerProgress()).frame(width: 88)
            }
          }
        }
      }
      if active {
        Text(store.data.clock?.restUntil != nil ? "휴식" : (store.data.clock?.started == nil ? "일시정지" : "공부 중")).foregroundStyle(accent)
      } else {
        Button { store.start(project: p.id, entry: nil, focusMinutes: focusMinutes) } label: {
          Label("공부 시작", systemImage: "play.fill")
        }.plannerPrimary().disabled(store.data.clock != nil)
          .help(store.data.clock == nil ? title : "진행 중인 집중을 먼저 종료하세요.")
      }
    }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 12))
      .overlay { RoundedRectangle(cornerRadius: 12).stroke(active ? accent : Ink.rule) }
      .cardHover()
      .contextMenu { Button("책 정보 편집…") { nav.present(.project(p)) } }
  }

  private var history: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("공부 기록").font(.headline)
      if store.data.logs.isEmpty {
        Text("공부를 마치면 여기에 기록됩니다.").foregroundStyle(.secondary)
      }
      List(store.data.logs.sorted { $0.date > $1.date }) { log in
        Button { nav.present(.log(log)) } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(log.studyBook?.title ?? store.data.projects.first { $0.id == log.projectID }?.title
              ?? "자유 집중").lineLimit(1)
            HStack {
              Text(log.date.formatted(date: .abbreviated, time: .shortened))
              Spacer()
              Text(stopwatch(log.seconds)).monospacedDigit()
            }.foregroundStyle(.secondary).font(.caption)
          }.padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }.listStyle(.plain)
    }
  }
}
struct ProjectPicker: View {
  @EnvironmentObject var store: Store
  @Binding var selected: UUID?
  var body: some View {
    Picker("Project", selection: $selected) {
      Text("General").tag(nil as UUID?)
      ForEach(store.data.projects) { Text($0.title).tag(Optional($0.id)) }
    }
  }
}
struct LogEditor: View {
  @EnvironmentObject var store: Store
  let dismiss: () -> Void
  @LocalState var log: WorkLog
  let original: WorkLog?
  @LocalState private var warning = ""
  var body: some View {
    VStack(alignment: .leading) {
      sectionTitle("Time record")
      Form {
        DatePicker("Date", selection: $log.date)
        TextField(
          "Minutes", value: Binding(get: { log.seconds / 60 }, set: { log.seconds = $0 * 60 }),
          format: .number)
        ProjectPicker(selected: $log.projectID)
        Picker("Event", selection: $log.entryID) {
          Text("None").tag(nil as UUID?)
          ForEach(store.data.entries) { Text($0.title).tag(Optional($0.id)) }
        }
        .onChange(of: log.entryID) { _, id in
          if let p = store.data.entries.first(where: { $0.id == id })?.projectID {
            log.projectID = p
          }
        }
      }
      Text(warning).foregroundStyle(.red)
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }
        Button("Save") {
          let ok = store.change { a in
            var log = self.log
            guard a.logs.first(where: { $0.id == log.id }) == original else {
              throw PlannerError("기록이 변경되었거나 삭제되었습니다. 다시 열어 주세요.")
            }
            if original == nil || original?.projectID != log.projectID {
              log.studyBook = a.projects.first { $0.id == log.projectID && $0.kind == .study }?.book.map(StudyBook.init)
            }
            if let i = a.logs.firstIndex(where: { $0.id == log.id }) {
              a.logs[i] = log
            } else {
              a.logs.append(log)
            }
          }
          if ok {
            dismiss()
          } else {
            warning = store.message ?? "Save failed"
            store.message = nil
          }
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 460)
  }
}
