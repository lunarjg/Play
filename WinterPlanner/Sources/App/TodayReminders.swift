import SwiftUI

private struct DashboardTask: Identifiable {
  enum Source {
    case local(LocalTodayTask)
    case apple(AppleReminders.Row)
  }
  let id: String
  let title: String
  let bucket: TaskBucket
  let due: Date?
  let timed: Bool
  let source: Source

  init(_ local: LocalTodayTask) {
    id = "local:" + local.id
    title = local.entry.title
    bucket = local.bucket
    due = local.due
    timed = !local.entry.allDay
    source = .local(local)
  }

  init?(_ row: AppleReminders.Row, on day: Date) {
    guard !row.completed, let group = TaskBucket.classify(row.due, on: day) else { return nil }
    id = "apple:" + row.id
    title = row.title
    bucket = group
    due = row.due
    timed = row.deadline?.hour != nil
    source = .apple(row)
  }

  var subtitle: String {
    var parts = [String]()
    switch source {
    case .apple(let row): parts.append("Apple · " + row.list)
    case .local(let local):
      parts.append(local.occurrence == nil ? "Planner" : "Planner · 이번 회차")
    }
    if let due {
      if bucket == .overdue || timed {
        parts.append(due.formatted(date: bucket == .overdue ? .abbreviated : .omitted,
          time: timed ? .shortened : .omitted))
      }
    }
    return parts.joined(separator: " · ")
  }
}

struct TodayReminders: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject private var apple: AppleCalendar
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var nav: Navigation
  @EnvironmentObject private var reminders: AppleReminders
  var motion = PlannerMotion()
  @LocalState private var completedTitle = ""
  @LocalState private var confirmation = 0
  @LocalState private var pending: AppleReminders.Row?
  let day: Date

  private var rows: [DashboardTask] {
    let local = LocalTodayTask.make(apple.visible(store.data.entries), on: day).map(DashboardTask.init)
    let external = reminders.items.compactMap { DashboardTask($0, on: day) }
    return (local + external).sorted {
      ($0.due ?? .distantFuture, $0.title, $0.id) < ($1.due ?? .distantFuture, $1.title, $1.id)
    }
  }

  var body: some View {
    let tasks = rows
    VStack(spacing: 10) {
      HStack {
        Button {
          nav.showReminders = true
          nav.page = .plans
        } label: {
          HStack {
            Label("할 일과 미리 알림", systemImage: "checklist")
            Spacer()
            Image(systemName: "chevron.right")
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).font(.headline)
        Button {
          nav.present(.newEvent(Entry(start: day, end: day, isTask: true)))
        } label: { Image(systemName: "plus") }.help("오늘 할 일 추가").accessibilityLabel("오늘 할 일 추가")
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          if reminders.loading { ProgressView().controlSize(.small) }
          if !reminders.message.isEmpty { Text(reminders.message).font(.caption) }
          if tasks.isEmpty && !reminders.loading {
            Text("오늘까지 남은 할 일이 없습니다.").foregroundStyle(.secondary)
          }
          ForEach(TaskBucket.allCases, id: \.self) { bucket in
            let group = tasks.filter { $0.bucket == bucket }
            if !group.isEmpty {
              Text("\(bucket.rawValue) · \(group.count)").font(.subheadline.bold())
                .foregroundStyle(bucket == .overdue ? Color.red : Color.secondary)
              ForEach(group) { task in
                taskRow(task).transition(motion.enabled
                  ? .asymmetric(insertion: .opacity, removal: .opacity.combined(with: .offset(x: 14)))
                  : .identity)
              }
            }
          }
        }.padding(.trailing, 6)
          .animation(motion.quick, value: tasks.count)
      }
    }.overlay(alignment: .bottom) {
      if !completedTitle.isEmpty {
        Label(completedTitle + " 완료", systemImage: "checkmark.circle.fill")
          .font(.callout.bold()).foregroundStyle(accent).lineLimit(1)
          .padding(.horizontal, 14).padding(.vertical, 9).plannerGlass()
          .allowsHitTesting(false).transition(motion.reveal)
      }
    }
    .task(id: confirmation) {
      guard confirmation > 0 else { return }
      do { try await Task.sleep(for: .seconds(1.3)) } catch { return }
      withAnimation(motion.quick) { completedTitle = "" }
    }
    .confirmationDialog("Apple 미리 알림 원본을 완료할까요?", isPresented: Binding(
      get: { pending != nil }, set: { if !$0 { pending = nil } }),
      titleVisibility: .visible, presenting: pending
    ) { row in
      Button(row.recurring ? "이번 회차 완료" : "원본 완료") {
        if let error = reminders.complete(row, store: store) { store.message = error }
        else { showCompletion(row.title) }
      }
      Button("취소", role: .cancel) {}
    } message: { row in
      Text("\(row.list) · \(row.title)\nApple 기기에 동기화되며 Planner의 실행 취소가 적용되지 않습니다.")
    }
  }

  private func showCompletion(_ title: String) {
    confirmation &+= 1
    withAnimation(motion.settle) { completedTitle = title }
  }

  private func taskRow(_ task: DashboardTask) -> some View {
    HStack(alignment: .top, spacing: 8) {
      switch task.source {
      case .local(let local):
        Button {
          if local.complete(in: store) { showCompletion(task.title) }
        } label: {
          Image(systemName: "circle").font(.title3)
        }.accessibilityLabel(task.title + (local.occurrence == nil ? " 완료" : " 이번 회차 완료"))
        Button {
          if let event = local.occurrence { nav.present(.details(event)) }
          else { nav.present(.event(local.entry)) }
        } label: { description(task) }
      case .apple(let row):
        if reminders.allowWrites && row.writable {
          Button { pending = row } label: { Image(systemName: "circle").font(.title3) }
            .accessibilityLabel(task.title + " Apple 원본 완료 확인").disabled(reminders.loading)
          Button { reminders.edit(store: store, row: row) } label: { description(task) }
        } else {
          Image(systemName: "lock").foregroundStyle(.secondary).accessibilityLabel("읽기 전용")
          description(task).help("읽기 전용 · 설정에서 Apple 미리 알림 편집을 허용하세요.")
        }
      }
    }.buttonStyle(.plain)
  }

  private func description(_ task: DashboardTask) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(task.title).lineLimit(2)
      Text(task.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
  }
}
