import SwiftUI

struct TextbookChoice {
  let book: CatalogBook
  let from: Int, through: Int, finished: Bool
}

extension Project {
  // Applies a picker choice. Re-picking the linked book changes the range.
  mutating func apply(_ choice: TextbookChoice, catalog: Catalog?) throws {
    var next = self
    try next.link(choice.book, catalogVersion: catalog?.version)
    try next.plan(
      from: choice.from, through: choice.through, finished: choice.finished)
    self = next
  }
}

// Search the bundled catalog by title, author or chapter title, filter by field, and choose the
// chapter goal. `onLink` returns an error message, or nil when the choice was accepted.
struct TextbookPicker: View {
  @Environment(\.plannerAccent) private var accent
  let catalog: Catalog?
  let close: (() -> Void)?
  let onLink: (TextbookChoice) -> String?
  @Environment(\.dismiss) var dismiss
  @LocalState private var query = ""
  @LocalState private var field = ""
  @LocalState private var selected: String?
  @LocalState private var from = 1
  @LocalState private var through = 1
  @LocalState private var finished = true
  @LocalState private var error = ""

  init(catalog: Catalog?, current: Project? = nil, close: (() -> Void)? = nil, onLink: @escaping (TextbookChoice) -> String?) {
    self.catalog = catalog
    self.close = close
    self.onLink = onLink
    if let p = current, let b = p.book {
      _selected = LocalState(initialValue: b.id)
      _from = LocalState(initialValue: min(p.baseline + 1, p.chapters))
      _through = LocalState(initialValue: max(p.target, min(p.baseline + 1, p.chapters)))
      _finished = LocalState(initialValue: p.baseline > 0 && (1...p.baseline).allSatisfy { p.done.contains($0) })
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionTitle("교재 검색")
      if let catalog {
        searchBar(catalog)
        HStack(alignment: .top, spacing: 0) {
          results(catalog).frame(width: 330)
          Divider()
          detail(catalog).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
      } else {
        ContentUnavailableView(
          "Textbook catalog unavailable", systemImage: "books.vertical",
          description: Text("Reinstall Winter Planner to restore the bundled catalog."))
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("취소") { if let close { close() } else { dismiss() } }.keyboardShortcut(.cancelAction)
        Button(close == nil ? "교재 연결" : "책장에 추가") {
          guard let id = selected, let book = catalog?.book(id) else { return }
          let choice = TextbookChoice(
            book: book, from: from, through: max(from, through), finished: finished && from > 1)
          if let message = onLink(choice) { error = message } else { if let close { close() } else { dismiss() } }
        }.keyboardShortcut(.defaultAction)
          .disabled(selected.flatMap { catalog?.book($0) }?.hasChapters != true)
      }
    }.padding(20).frame(width: 860, height: 620)
      .onChange(of: selected) { _, id in
        let count = id.flatMap { catalog?.book($0) }?.stages.count ?? 1
        from = 1
        through = max(1, count)
        error = ""
      }
      .onChange(of: from) { _, n in if through < n { through = n } }
  }

  private func searchBar(_ catalog: Catalog) -> some View {
    HStack {
      TextField("제목, 저자 또는 장 제목 검색", text: $query).textFieldStyle(.roundedBorder)
      Picker("분야", selection: $field) {
        Text("전체 분야").tag("")
        ForEach(catalog.categories.sorted { $0.en < $1.en }) { c in
          Text("\(c.en) · \(c.ko)").tag(c.key)
        }
      }.frame(width: 300)
    }
  }

  private func fields(_ book: CatalogBook, _ catalog: Catalog) -> String {
    book.categories.compactMap { catalog.category($0) }.map { "\($0.en) (\($0.ko))" }
      .joined(separator: ", ")
  }

  private func results(_ catalog: Catalog) -> some View {
    let matches = catalog.search(query, category: field.isEmpty ? nil : field)
    return List(matches, selection: $selected) { m in
      VStack(alignment: .leading, spacing: 2) {
        Text(m.book.title).font(.headline)
        Text([m.book.author, m.book.edition ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
          .font(.caption).foregroundStyle(.secondary)
        Text(
          m.book.hasChapters
            ? "\(m.book.stages.count) chapters" : "No chapters available"
        ).font(.caption).monospacedDigit()
        Text(fields(m.book, catalog)).font(.caption2).foregroundStyle(.secondary)
        if !query.isEmpty, !m.chapters.isEmpty {
          let stages = m.book.ordered
          Text("Chapter match: " + m.chapters.prefix(2).map { stages[$0 - 1].title }.joined(separator: "; "))
            .font(.caption2).foregroundStyle(accent).lineLimit(2)
        }
      }.padding(.vertical, 2).opacity(m.book.hasChapters ? 1 : 0.55)
    }.overlay {
      if matches.isEmpty {
        ContentUnavailableView.search(text: query)
      }
    }
  }

  private func name(_ s: CatalogStage, _ n: Int) -> String {
    (s.label.isEmpty ? "\(n)" : s.label) + ". " + s.title
  }

  @ViewBuilder private func detail(_ catalog: Catalog) -> some View {
    if let id = selected, let book = catalog.book(id) {
      let stages = book.ordered
      VStack(alignment: .leading, spacing: 8) {
        Text(book.title).font(.title3.weight(.medium))
        Text([book.author, book.edition ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
          .foregroundStyle(.secondary)
        Text(fields(book, catalog)).font(.caption).foregroundStyle(.secondary)
        if stages.isEmpty {
          Text("This book has no chapter list yet. Choose another book or track it without a link.")
            .foregroundStyle(.secondary)
        } else {
          rangeControls(stages)
          chapterList(stages)
        }
      }.padding(.leading, 14)
    } else {
      Text("Select a book to see its chapters.").foregroundStyle(.secondary).padding(14)
    }
  }

  @ViewBuilder private func rangeControls(_ stages: [CatalogStage]) -> some View {
    let count = stages.count
    let start = min(max(1, from), count)
    let end = min(max(start, through), count)
    Picker("시작 장", selection: $from) {
      ForEach(1...count, id: \.self) { n in Text(name(stages[n - 1], n)).tag(n) }
    }
    Picker("마지막 장", selection: $through) {
      ForEach(start...count, id: \.self) { n in Text(name(stages[n - 1], n)).tag(n) }
    }
    Toggle("시작 장 이전은 이미 공부했어요", isOn: $finished).disabled(start == 1)
    Text("Goal: \(end - start + 1) chapters").font(.callout).foregroundStyle(accent)
  }

  private func chapterList(_ stages: [CatalogStage]) -> some View {
    let start = max(1, from)
    let end = max(start, through)
    return List(Array(stages.enumerated()), id: \.offset) { item in
      let n = item.offset + 1
      HStack {
        Text(name(item.element, n)).lineLimit(1)
        Spacer()
      }.foregroundStyle((start...end).contains(n) ? Color.primary : Color.secondary)
        .help(item.element.why ?? "")
    }
  }
}
