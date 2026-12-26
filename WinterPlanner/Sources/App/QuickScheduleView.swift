import SwiftUI

struct QuickScheduleButton: View {
  @EnvironmentObject private var nav: Navigation
  @LocalState private var showing = false
  @LocalState private var base = Date()
  @LocalState private var text = ""

  var body: some View {
    Button {
      base = nav.page == .today ? Date() : nav.date
      showing = true
    } label: {
      Image(systemName: "bolt.fill").frame(width: 34, height: 32).contentShape(Rectangle())
    }.accessibilityLabel("빠른 입력과 템플릿").help("빠른 입력과 템플릿 (⇧⌘N)")
      .keyboardShortcut("n", modifiers: [.command, .shift])
      .popover(isPresented: $showing) {
        QuickSchedulePanel(base: $base, text: $text) { entry in
          showing = false
          DispatchQueue.main.async {
            let busy = nav.editorIsOpen()
            nav.present(.newEvent(entry))
            if !busy { text = "" }
          }
        }
      }
  }
}

private struct QuickSchedulePanel: View {
  @EnvironmentObject private var store: Store
  @Binding var base: Date
  @Binding var text: String
  let open: (Entry) -> Void
  @AppStorage(ScheduleTemplate.key) private var raw = Data()
  @FocusState private var focused: Bool
  @LocalState private var message = ""
  @LocalState private var removing: ScheduleTemplate?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("빠른 입력", systemImage: "bolt.fill").font(.headline)
        Spacer()
        DatePicker("기준일", selection: $base, displayedComponents: .date)
      }
      TextField("매주 월요일 14:00~16:00 수학 공부", text: $text)
        .textFieldStyle(.roundedBorder).focused($focused).onSubmit(submit)
        .onChange(of: text) { _, _ in message = "" }
        .onChange(of: base) { _, _ in message = "" }
      HStack {
        if let preview = try? QuickSchedule.parse(text, base: base) {
          Label(summary(preview), systemImage: preview.frequency == .weekly ? "repeat" : "calendar")
            .font(.callout).fixedSize(horizontal: false, vertical: true)
        } else {
          Text("날짜 생략 시 기준일, 시간 생략 시 종일").font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button("초안 열기", action: submit).disabled(text.isEmpty)
      }
      Divider()
      Label("내 템플릿", systemImage: "square.stack").font(.headline)
      if let templates = try? ScheduleTemplate.read(raw) {
        if templates.isEmpty {
          Text("일정 편집 창에서 ‘템플릿 저장’을 누르면 여기에 추가됩니다.")
            .font(.callout).foregroundStyle(.secondary)
        } else {
          ScrollView {
            LazyVStack(spacing: 8) {
              ForEach(templates) { template in
                HStack {
                  Button {
                    do { open(try template.draft(on: base, projects: store.data.projects)) }
                    catch { message = error.localizedDescription }
                  } label: {
                    HStack {
                      Text(template.sample.title).lineLimit(1)
                      Spacer()
                      if let date = template.sample.start, !template.sample.allDay {
                        Text(date, style: .time)
                          .environment(\.timeZone, TimeZone(identifier: template.sample.zone) ?? .current)
                          .foregroundStyle(.secondary)
                      } else { Text("종일").foregroundStyle(.secondary) }
                    }.contentShape(Rectangle())
                  }.buttonStyle(.plain).help("기준일에 새 초안 열기")
                  Button { removing = template } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).accessibilityLabel("템플릿 삭제")
                }
              }
            }
          }.frame(height: min(168, CGFloat(templates.count) * 32))
        }
      } else { Text("템플릿을 읽을 수 없습니다.") }
      if !message.isEmpty { Text(message).foregroundStyle(.red).font(.callout) }
    }.buttonStyle(.automatic).padding(18).frame(width: 390).onAppear { focused = true }
      .confirmationDialog("템플릿만 삭제할까요?", isPresented: Binding(
        get: { removing != nil }, set: { if !$0 { removing = nil } }
      ), titleVisibility: .visible, presenting: removing) { item in
        Button("삭제", role: .destructive) {
          do { raw = try JSONEncoder().encode(ScheduleTemplate.read(raw).filter { $0.id != item.id }) }
          catch { message = error.localizedDescription }
        }
        Button("취소", role: .cancel) {}
      } message: { Text($0.sample.title) }
  }

  private func summary(_ entry: Entry) -> String {
    guard let start = entry.start, let end = entry.end else { return "" }
    let prefix = entry.frequency == .weekly ? "매주 · " : ""
    let date = start.formatted(.dateTime.year().month().day().weekday())
    if entry.allDay { return prefix + date + " · 종일" }
    let finish = end.formatted(date: Dates.local.isDate(start, inSameDayAs: end) ? .omitted : .abbreviated,
                               time: .shortened)
    return prefix + date + " · " + start.formatted(date: .omitted, time: .shortened) + " – " + finish
  }

  private func submit() {
    do { open(try QuickSchedule.parse(text, base: base)) }
    catch { message = error.localizedDescription }
  }
}

struct SaveTemplateButton: View {
  let entry: Entry
  @AppStorage(ScheduleTemplate.key) private var raw = Data()
  @LocalState private var message = ""

  var body: some View {
    Button("템플릿 저장") {
      do {
        var rows = try ScheduleTemplate.read(raw)
        rows.insert(try ScheduleTemplate(entry), at: 0)
        let data = try JSONEncoder().encode(rows)
        guard data.count <= 512_000 else { throw PlannerError("저장 공간이 부족합니다. 사용하지 않는 템플릿을 삭제하세요.") }
        raw = data
        message = "이 Mac에 템플릿을 저장했습니다."
      } catch { message = error.localizedDescription }
    }.help("메모와 알림을 포함해 이 Mac에 저장합니다. 반복과 D-Day는 제외합니다.")
      .alert("내 템플릿", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
        Button("확인") { message = "" }
      } message: { Text(message) }
  }
}
