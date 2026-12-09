import SwiftUI

struct TextbookChoice {
  let book: CatalogBook
  let from: Int, through: Int, finished: Bool, award: Bool
}

extension Project {
  // Applies a picker choice. Re-picking the linked book keeps its locked XP and changes the range.
  mutating func apply(_ choice: TextbookChoice, catalog: Catalog?) throws {
    var next = self
    try next.link(choice.book, catalogVersion: catalog?.version)
    try next.plan(
      from: choice.from, through: choice.through, finished: choice.finished, award: choice.award)
    self = next
  }
}

// Search the bundled catalog by title, author or chapter title, filter by field, and choose the
// chapter goal. `onLink` returns an error message, or nil when the choice was accepted.
struct TextbookPicker: View {
  let catalog: Catalog?
  let onLink: (TextbookChoice) -> String?
  @Environment(\.dismiss) var dismiss
  @LocalState private var query = ""
  @LocalState private var field = ""
  @LocalState private var selected: String?
  @LocalState private var from = 1
  @LocalState private var through = 1
  @LocalState private var finished = true
  @LocalState private var award = false
  @LocalState private var error = ""

  init(
    catalog: Catalog?, current: Project? = nil, book: String? = nil,
    onLink: @escaping (TextbookChoice) -> String?
  ) {
    self.catalog = catalog
    self.onLink = onLink
    if let id = book, let b = catalog?.book(id) {
      _selected = LocalState(initialValue: id)
      _query = LocalState(initialValue: b.title)
      _through = LocalState(initialValue: max(1, b.stages.count))
    }
    if let p = current, let b = p.book {
      _selected = LocalState(initialValue: b.id)
      _from = LocalState(initialValue: min(p.baseline + 1, p.chapters))
      _through = LocalState(initialValue: max(p.target, min(p.baseline + 1, p.chapters)))
      _finished = LocalState(initialValue: p.baseline > 0 && (1...p.baseline).allSatisfy { p.done.contains($0) })
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionTitle("Find textbook")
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
          description: Text("Reinstall Math Atlas to restore the bundled catalog."))
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Link textbook") {
          guard let id = selected, let book = catalog?.book(id) else { return }
          let choice = TextbookChoice(
            book: book, from: from, through: max(from, through), finished: finished && from > 1,
            award: award && finished && from > 1)
          if let message = onLink(choice) { error = message } else { dismiss() }
        }.keyboardShortcut(.defaultAction)
          .disabled(selected.flatMap { catalog?.book($0) }?.scored != true)
      }
    }.padding(20).frame(width: 860, height: 620)
      .onChange(of: selected) { _, id in
        let count = id.flatMap { catalog?.book($0) }?.stages.count ?? 1
        from = 1
        through = max(1, count)
        award = false
        error = ""
      }
      .onChange(of: from) { _, n in if through < n { through = n } }
  }

  private func searchBar(_ catalog: Catalog) -> some View {
    HStack {
      TextField("Search title, author or chapter", text: $query).textFieldStyle(.roundedBorder)
      Picker("Field", selection: $field) {
        Text("All fields").tag("")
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
          m.book.scored
            ? "\(m.book.stages.count) chapters · \(m.book.xpTotal) XP" : "Not yet scored"
        ).font(.caption).monospacedDigit()
        Text(fields(m.book, catalog)).font(.caption2).foregroundStyle(.secondary)
        if !query.isEmpty, !m.chapters.isEmpty {
          let stages = m.book.ordered
          Text("Chapter match: " + m.chapters.prefix(2).map { stages[$0 - 1].title }.joined(separator: "; "))
            .font(.caption2).foregroundStyle(Ink.green).lineLimit(2)
        }
      }.padding(.vertical, 2).opacity(m.book.scored ? 1 : 0.55)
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
          Text("This book has no chapter XP yet. Choose another book or track it without a link.")
            .foregroundStyle(.secondary)
        } else {
          rangeControls(stages)
          chapterList(stages)
        }
      }.padding(.leading, 14)
    } else {
      Text("Select a book to see its chapters and XP.").foregroundStyle(.secondary).padding(14)
    }
  }

  @ViewBuilder private func rangeControls(_ stages: [CatalogStage]) -> some View {
    let count = stages.count
    let start = min(max(1, from), count)
    let end = min(max(start, through), count)
    Picker("Goal from", selection: $from) {
      ForEach(1...count, id: \.self) { n in Text(name(stages[n - 1], n)).tag(n) }
    }
    Picker("Through", selection: $through) {
      ForEach(start...count, id: \.self) { n in Text(name(stages[n - 1], n)).tag(n) }
    }
    Toggle("Chapters before the goal are already finished", isOn: $finished).disabled(start == 1)
    Toggle("Award XP for those finished chapters now", isOn: $award)
      .disabled(start == 1 || !finished)
      .help("Off: earlier chapters count as cleared history without XP.")
    let goalXP = stages[(start - 1)..<end].reduce(0) { $0 + $1.xp }
    let earlierXP = award && finished ? stages[0..<(start - 1)].reduce(0) { $0 + $1.xp } : 0
    Text(
      "Goal: \(end - start + 1) chapters · \(goalXP) XP plus a 50 XP target bonus"
        + (earlierXP > 0 ? " · \(earlierXP) XP awarded now for earlier chapters" : "")
    ).font(.callout).foregroundStyle(Ink.green)
    Text("Chapter XP is locked when you link the book; later catalog updates do not change it.")
      .font(.caption).foregroundStyle(.secondary)
  }

  private func chapterList(_ stages: [CatalogStage]) -> some View {
    let start = max(1, from)
    let end = max(start, through)
    return List(Array(stages.enumerated()), id: \.offset) { item in
      let n = item.offset + 1
      HStack {
        Text(name(item.element, n)).lineLimit(1)
        Spacer()
        Text("\(item.element.xp) XP").monospacedDigit()
      }.foregroundStyle((start...end).contains(n) ? Color.primary : Color.secondary)
        .help(item.element.why ?? "")
    }
  }
}
