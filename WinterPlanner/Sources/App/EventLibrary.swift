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
  @EnvironmentObject private var nav: Navigation
  @Environment(\.plannerAccent) private var accent
  @EnvironmentObject var store: Store
  @EnvironmentObject var apple: AppleCalendar
  @LocalState var trash: Bool
  let open: (Sheet) -> Void
  let close: () -> Void
  @LocalState private var query = ""
  @LocalState private var scope = LibraryScope.all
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
        TextField(trash ? "제목 또는 메모 검색" : "제목, 메모, 외부 캘린더 이름 검색", text: $query).focused($typing)
        if !query.isEmpty { Button("지우기") { query = ""; typing = true } }
      }
      if !trash {
        Picker("검색 범위", selection: $scope) {
          ForEach(LibraryScope.allCases, id: \.self) { filter in
            Text(filter.rawValue).tag(filter)
          }
        }.labelsHidden().pickerStyle(.segmented)
      }
      VStack(spacing: 0) {
        if trash { deletedList } else { searchList }
      }.plannerArrival(trash ? 1 : 0, style: .horizontal)
      Text(footer)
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

  private var footer: String {
    if trash { return "이 앱에서 삭제한 일정만 보관합니다. 영구 삭제는 실행 취소할 수 없습니다." }
    switch scope {
    case .hidden: return "외부 일정은 불러온 기간에만 제목이 보입니다. 다시 표시는 원본을 변경하지 않습니다."
    case .external: return "현재 불러온 외부 일정만 검색합니다. 숨긴 회차는 숨김에서 확인하세요."
    case .events: return "할 일을 제외한 내 일정과 복제한 일정을 검색합니다."
    case .tasks: return "날짜가 없거나 완료한 할 일도 포함합니다."
    case .all: return "숨긴 내 일정도 포함합니다. 외부 일정은 현재 불러온 기간만 검색합니다."
    }
  }

  private var searchList: some View {
    let search = LibraryQuery(query)
    let local = store.data.entries.filter {
      scope.includesLocal($0, hidden: apple.hiddenLocal.contains($0.id)) && search.matches($0)
    }
      .map { ($0, $0.displayedStart() ?? .distantFuture) }
      .sorted { ($0.1, $0.0.title) < ($1.1, $1.0.title) }
      .map { $0.0 }
    let external: [Occurrence] = scope == .all || scope == .external
      ? apple.events.filter { search.matches($0.item, source: $0.externalSource) }.sorted { $0.start < $1.start }
      : []
    let hidden = scope == .hidden ? apple.hiddenRows(matching: search) : []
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
      if !hidden.isEmpty {
        Section("숨긴 외부 일정 · \(hidden.count)") {
          ForEach(hidden) { result in HiddenCalendarRow(row: result) }
        }
      }
    }.overlay {
      if local.isEmpty && external.isEmpty && hidden.isEmpty {
        ContentUnavailableView(query.isEmpty ? "해당 항목이 없습니다" : "검색 결과가 없습니다",
          systemImage: "magnifyingglass")
      }
    }
  }

  private func row(_ item: Entry, external: Occurrence?) -> some View {
    let start = external?.start ?? item.displayedStart()
    return HStack {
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
          if let date = start {
            Text(date.formatted(date: .abbreviated, time: item.allDay ? .omitted : .shortened))
              .foregroundStyle(.secondary)
          }
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      if external == nil && apple.hiddenLocal.contains(item.id) {
        Button(item.frequency == .none ? "다시 표시" : "반복 전체 표시") {
          apple.setLocalHidden(item.id, false)
        }.buttonStyle(.borderless).fixedSize()
      } else if let start, item.status != .unscheduled {
        Button {
          nav.jump(to: start)
          close()
          nav.revealCalendar()
        } label: {
          Image(systemName: "calendar.badge.clock")
        }.buttonStyle(.borderless).help(item.frequency == .none ? "달력에서 보기" : "반복 시작일로 이동")
          .accessibilityLabel("달력에서 보기")
      }
      Menu { EventActions(item: item, occurrence: external, open: open) } label: {
        Image(systemName: "ellipsis.circle")
      }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("일정 작업")
    }.padding(.vertical, 4).contextMenu { EventActions(item: item, occurrence: external, open: open) }
  }

  private var deletedList: some View {
    let search = LibraryQuery(query)
    let deleted = (store.data.trash ?? []).reversed().filter { search.matches($0.item) }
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
