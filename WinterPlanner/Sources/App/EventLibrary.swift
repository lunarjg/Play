import SwiftUI

// Calendar bars, the day list and search share actions. External changes always
// go through the original event's permission and confirmation screen.
struct EventActions: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var apple: AppleCalendar
  let item: Entry
  var occurrence: Occurrence? = nil
  let open: (Sheet) -> Void

  var body: some View {
    if let external = occurrence, external.externalID != nil {
      Button("원본 보기 및 편집…") { open(.external(external)) }
      Button("제목과 시간을 내 일정으로 복제…") {
        var draft = item.duplicate()
        draft.notes = ""
        if draft.allDay { draft.zone = Dates.local.timeZone.identifier }
        open(.newEvent(draft))
      }
      Button("이 회차 숨기기") { apple.hide(external) }
      if external.externalWritable {
        Button("원본 삭제 확인…", role: .destructive) { open(.external(external)) }
      }
    } else {
      if let occurrence, occurrence.seriesStart != nil {
        Button("이번 회차 편집 또는 삭제…") { open(.details(occurrence)) }
      }
      Button(item.frequency == .none ? "편집…" : "반복 전체 편집…") { open(.event(item)) }
      Button("복제…") { open(.newEvent(item.duplicate())) }
      if item.start != nil {
        let hidden = apple.hiddenLocal.contains(item.id)
        Button(hidden ? "다시 표시" : (item.frequency == .none ? "숨기기" : "반복 전체 숨기기")) {
          apple.setLocalHidden(item.id, !hidden)
        }
      }
      Divider()
      Button(item.frequency == .none ? "휴지통으로 이동" : "반복 전체를 휴지통으로 이동", role: .destructive) {
        if store.delete(item) { apple.setLocalHidden(item.id, false) }
      }
    }
  }
}

struct EventLibrary: View {
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject var store: Store
  @EnvironmentObject var apple: AppleCalendar
  @LocalState var trash: Bool
  let open: (Sheet) -> Void
  let close: () -> Void
  @LocalState private var query = ""
  @LocalState private var removing: DeletedEntry?
  @FocusState private var typing: Bool

  var body: some View {
    VStack(spacing: 12) {
      HStack {
        Picker("목록", selection: $trash) {
          Text("일정 검색").tag(false)
          Text("휴지통 (\(store.data.trash?.count ?? 0))").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 248)
        Spacer()
        Button("닫기", action: close).keyboardShortcut(.cancelAction)
      }
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("제목 또는 메모 검색", text: $query).focused($typing)
        if !query.isEmpty { Button("지우기") { query = ""; typing = true } }
      }
      VStack(spacing: 0) {
        if trash { deletedList } else { searchList }
      }.plannerArrival(trash ? 1 : 0, style: .horizontal)
      Text(trash ? "이 앱에서 삭제한 일정만 보관합니다. 영구 삭제는 실행 취소할 수 없습니다."
                 : "내 일정은 숨긴 항목과 할 일까지 검색합니다. 외부 일정은 현재 불러온 기간만 검색합니다.")
        .font(.caption).foregroundStyle(.secondary)
    }.padding(18).frame(width: 580, height: 480)
      .onAppear { typing = !trash }
      .confirmationDialog("휴지통에서 영구 삭제할까요?", isPresented: Binding(
        get: { removing != nil }, set: { if !$0 { removing = nil } }
      ), titleVisibility: .visible, presenting: removing) { row in
        Button("영구 삭제", role: .destructive) { store.purge(row) }
        Button("취소", role: .cancel) {}
      } message: { row in Text(row.item.title) }
  }

  private var searchList: some View {
    let local = store.data.entries.filter { $0.matches(query) }
      .sorted { ($0.start ?? .distantFuture, $0.title) < ($1.start ?? .distantFuture, $1.title) }
    let external = apple.events.filter { $0.item.matches(query) }.sorted { $0.start < $1.start }
    return List {
      if !local.isEmpty {
        Section("Winter Planner · \(local.count)") {
          ForEach(local) { item in row(item, external: nil) }
        }
      }
      if !external.isEmpty {
        Section("외부 일정 · \(external.count)") {
          ForEach(external) { event in row(event.item, external: event) }
        }
      }
    }.overlay {
      if local.isEmpty && external.isEmpty {
        ContentUnavailableView("일정이 없습니다", systemImage: "magnifyingglass")
      }
    }
  }

  private func row(_ item: Entry, external: Occurrence?) -> some View {
    HStack {
      Button {
        if let external { open(.external(external)) } else { open(.event(item)) }
      } label: {
        HStack {
          Image(systemName: external != nil ? "calendar" : item.isTask == true ? "checklist" : "circle.fill")
            .foregroundStyle(accent)
          VStack(alignment: .leading) {
            Text(item.title).lineLimit(1)
            if let external { Text(external.externalSource).font(.caption).foregroundStyle(.secondary) }
          }
          Spacer()
          if apple.hiddenLocal.contains(item.id) { Image(systemName: "eye.slash") }
          if item.frequency != .none { Image(systemName: "repeat") }
          if let date = item.start {
            Text(date.formatted(date: .abbreviated, time: item.allDay ? .omitted : .shortened))
              .foregroundStyle(.secondary)
          }
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      Menu { EventActions(item: item, occurrence: external, open: open) } label: {
        Image(systemName: "ellipsis.circle")
      }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("일정 작업")
    }.padding(.vertical, 4).contextMenu { EventActions(item: item, occurrence: external, open: open) }
  }

  private var deletedList: some View {
    let deleted = (store.data.trash ?? []).reversed().filter { $0.item.matches(query) }
    return List(deleted) { row in
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text(row.item.title).lineLimit(1)
          Text("삭제 · " + row.deleted.formatted()).font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button("복원") { store.recover(row) }
        Button("영구 삭제…", role: .destructive) { removing = row }
      }.buttonStyle(.borderless).padding(.vertical, 3)
    }.overlay {
      if deleted.isEmpty { ContentUnavailableView("삭제된 일정이 없습니다", systemImage: "trash") }
    }
  }
}

// Resolve by day from live occurrences, never by the panel's truncated title.
struct MonthActions: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var apple: AppleCalendar
  let date: Date
  let open: (Sheet) -> Void
  var body: some View {
    Button("새 일정…") {
      var draft = Entry()
      draft.start = date
      draft.end = date
      open(.newEvent(draft))
    }
    Button("날짜별 목록…") { open(.day(date)) }
    Divider()
    let end = Dates.add(1, to: date)
    let local = apple.visible(store.data.entries).flatMap { Layout.occurrences($0, from: date, to: end) }
    let external = apple.events.filter { $0.start < end && $0.lastDay(in: Dates.local) >= date }
    ForEach((local + external).sorted { $0.start < $1.start }) { event in
      Menu {
        EventActions(item: event.item, occurrence: event, open: open)
      } label: {
        Text(event.item.title + (event.externalID == nil ? "" : " · " + event.externalSource))
      }
    }
  }
}
