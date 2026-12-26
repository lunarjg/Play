import SwiftUI
import UniformTypeIdentifiers

struct ImportSettings: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @EnvironmentObject var apple: AppleCalendar
  @AppStorage(Dates.sundayKey) private var sundayFirst = false
  let hostWindow: () -> NSWindow?
  @LocalState private var candidates: [Entry] = []
  @LocalState private var selected = Set<UUID>()
  @LocalState private var includeNotes = false
  @LocalState private var status = ""
  @LocalState private var reading = false
  @LocalState private var applePreview = false

  var body: some View {
    let today = nav.page == .today
    let weeks = Dates.weeks(today ? Date() : nav.date, weekly: today || nav.weekly,
      in: Dates.displayCalendar(sundayFirst: sundayFirst))
    let first = weeks[0]
    let end = Dates.add(7, to: weeks.last!)
    Section("외부 일정 가져오기") {
      Text("내 일정으로 복제합니다. 원본을 변경하지 않으며 이후 변경 사항은 동기화되지 않습니다.").font(.caption)
      HStack {
        Button("연결된 캘린더에서 선택…") {
          guard apple.canImport(from: first, to: end) else { return }
          preview(CalendarImport(events: apple.events, from: first, to: end))
          applePreview = true
        }.disabled(!apple.canImport(from: first, to: end) || reading)
        Button("ICS 파일 열기…", action: openFile).disabled(reading)
      }
      Text("연결된 일정 범위  \(first.formatted(date: .numeric, time: .omitted)) – \(Dates.add(-1, to: end).formatted(date: .numeric, time: .omitted))")
        .font(.caption)
      if !status.isEmpty { Text(status).font(.callout) }
      if !candidates.isEmpty {
        HStack {
          Button("전체 선택") { selected = Set(candidates.map(\.id)) }
          Button("선택 해제") { selected = [] }
          Toggle("메모 포함", isOn: $includeNotes)
        }
        ScrollView {
          LazyVStack(alignment: .leading) {
            ForEach(candidates) { row in
              Toggle(isOn: Binding(get: { selected.contains(row.id) }, set: { value in
                if value { selected.insert(row.id) } else { selected.remove(row.id) }
              })) {
                VStack(alignment: .leading) {
                  Text(row.title).lineLimit(1)
                  Text(interval(row)).font(.caption).foregroundStyle(.secondary)
                }
              }.toggleStyle(.checkbox)
            }
          }
        }.frame(height: 165)
        HStack {
          Button("\(selected.count)개 내 일정으로 저장", action: save).disabled(selected.isEmpty || reading || store.blocked)
          Button("취소") { clear(); status = "" }
        }
      }
    }
      .onChange(of: apple.selected) { _, _ in invalidateApplePreview() }
      .onChange(of: apple.connected) { _, _ in invalidateApplePreview() }
      .onChange(of: apple.hidden) { _, _ in invalidateApplePreview() }
      .onChange(of: weeks) { _, _ in invalidateApplePreview() }
  }

  private func invalidateApplePreview() {
    if applePreview { clear(); status = "표시 범위가 변경되었습니다. 일정을 다시 선택하세요." }
  }

  private func interval(_ row: Entry) -> String {
    guard let start = row.start, let end = row.end else { return "" }
    let style: Date.FormatStyle.TimeStyle = row.allDay ? .omitted : .shortened
    return start.formatted(date: .numeric, time: style) + " – " + end.formatted(date: .numeric, time: style)
  }

  private func clear() {
    applePreview = false
    candidates = []
    selected = []
    includeNotes = false
  }

  private func preview(_ result: CalendarImport) {
    clear()
    candidates = result.unique(excluding: store.data.entries).sorted { ($0.start ?? .distantPast) < ($1.start ?? .distantPast) }
    status = "가져올 수 있는 일정 \(candidates.count)개 · 중복 \(result.rows.count - candidates.count)개 · 지원하지 않거나 취소된 일정 \(result.skipped)개"
  }

  private func save() {
    if applePreview && !apple.connected { invalidateApplePreview(); return }
    var snapshot = CalendarImport()
    snapshot.rows = candidates.filter { selected.contains($0.id) }
    var rows = snapshot.unique(excluding: store.data.entries)
    if !includeNotes { for i in rows.indices { rows[i].notes = "" } }
    guard !rows.isEmpty else { clear(); status = "이미 저장된 일정입니다."; return }
    if store.batch([], to: rows) {
      clear()
      status = "\(rows.count)개 저장 완료. 원본 표시를 끄려면 아래에서 캘린더 선택을 해제하세요."
    } else { status = store.message ?? "저장하지 못했습니다." }
  }

  private func openFile() {
    guard let host = hostWindow() else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .data]
    panel.beginSheetModal(for: host) { response in
      guard response == .OK, let url = panel.url else { return }
      clear()
      reading = true
      status = "파일을 읽는 중…"
      Task { @MainActor in
        defer { reading = false }
        do {
          let result = try await Task.detached { try CalendarImport(ics: Files.read(url)) }.value
          preview(result)
        } catch { status = error.localizedDescription }
      }
    }
  }
}
