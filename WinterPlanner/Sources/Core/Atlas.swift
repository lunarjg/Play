import Foundation

// The Atlas home screen: catalog fields as map regions grouped into areas, books as settlements
// placed in their primary field, and roads between them. Everything here is a pure function of
// the planner archive and the catalog, so the map is identical on every launch and device.
// Mobile/Index.html mirrors this file (atlasSummary); core checks compare both.

struct AtlasArea: Equatable {
  let key: String, en: String, ko: String
  let fields: [String]
  let col: Int, row: Int
}
enum AtlasStatus: String { case unexplored, inProgress = "in-progress", cleared }
struct AtlasStage: Equatable {
  let n: Int, name: String, xp: Int
}
struct AtlasFrame: Equatable {
  var x = 0.0, y = 0.0, w = 0.0, h = 0.0
}
struct AtlasBook: Identifiable, Equatable {
  let id: String, title: String, author: String, edition: String
  let categories: [String]
  var primary: String? { categories.first }
  let chapters: Int, totalXP: Int, scored: Bool, inCatalog: Bool
  var status = AtlasStatus.unexplored
  var projectID: UUID?
  var done = 0, earnedXP = 0
  var next: AtlasStage?
  // 0 = unscored ruin, 1 hamlet, 2 town, 3 castle, 4 citadel (by total XP).
  var tier: Int {
    guard scored else { return 0 }
    return totalXP < 300 ? 1 : totalXP < 600 ? 2 : totalXP < 1000 ? 3 : 4
  }
  var x = 0.0, y = 0.0
}
struct AtlasRegion: Identifiable, Equatable {
  let key: String, en: String, ko: String, area: String
  // Era styling for the region (nil: plain medieval style) and the field's origin note.
  var era: CatalogEra? = nil
  var origin = ""
  var id: String { key }
  // Every book in this field (a book appears in each of its fields).
  var members: [String] = []
  // Books whose primary field is this one; only these are drawn here.
  var settled: [String] = []
  var inProgress = 0, cleared = 0, unexplored = 0, scored = 0
  // XP from linked books whose primary field is this one (never counted twice).
  var xp = 0
  // Completed chapters / chapters of the scored books in this field.
  var progress = 0.0
  var suggestions: [String] = []
  var suggestedByRoad = false
  var frame = AtlasFrame()
}
struct AtlasRoad: Equatable {
  let from: String, to: String, kind: String, why: String
  // From a cleared book to an unexplored scored one: the road ahead.
  var ahead = false
}

struct AtlasSummary {
  static let areas = [
    AtlasArea(
      key: "foundations", en: "Logic, Sets & Categories", ko: "논리·집합·범주",
      fields: ["set-theory", "category"], col: 0, row: 0),
    AtlasArea(
      key: "algebra", en: "Algebra", ko: "대수학",
      fields: [
        "linear-algebra", "general-algebra", "group-theory", "finite-groups", "rings", "fields",
        "commutative", "homological", "k-theory",
      ], col: 1, row: 0),
    AtlasArea(
      key: "representations", en: "Representation Theory", ko: "표현론",
      fields: ["rep-finite", "rep-general", "rep-compact", "alg-groups"], col: 2, row: 0),
    AtlasArea(
      key: "analysis", en: "Analysis", ko: "해석학",
      fields: [
        "basic-analysis", "measure", "complex", "scv", "fourier", "functional", "pde", "probability",
      ], col: 0, row: 1),
    AtlasArea(
      key: "geometry", en: "Geometry & Topology", ko: "기하·위상",
      fields: ["point-set", "alg-top", "diff-top", "diff-geom", "riemann-surfaces", "alg-geom"], col: 1,
      row: 1),
    AtlasArea(
      key: "numbers", en: "Number Theory", ko: "정수론",
      fields: ["elem-nt", "alg-nt", "modular"], col: 2, row: 1),
  ]
  static let other = AtlasArea(
    key: "other", en: "Uncharted Fields", ko: "기타 분야", fields: [], col: 0, row: 2)
  // Layout units. Every frame lies on a 16-unit grid (4 pixel dots) so roads can follow the gaps.
  static let cellW = 160.0, cellH = 96.0, header = 48.0, pad = 16.0, gap = 32.0
  static let areaHeader = 48.0, areaPad = 16.0, areaGap = 64.0, margin = 96.0, top = 160.0
  static let maxRows = 4, minCols = 2

  var books: [String: AtlasBook] = [:]
  var order: [String] = []
  var regions: [AtlasRegion] = []
  var areaFrames: [(area: AtlasArea, frame: AtlasFrame)] = []
  var roads: [AtlasRoad] = []
  var xp = 0, unplacedXP = 0
  var width = 0.0, height = 0.0

  init(_ a: Archive, catalog: Catalog) {
    // Books: the catalog, plus linked books that are no longer in it.
    for b in catalog.books {
      add(
        AtlasBook(
          id: b.id, title: b.title, author: b.author, edition: b.edition ?? "",
          categories: b.categories, chapters: b.stages.count, totalXP: b.xpTotal, scored: b.scored,
          inCatalog: true))
    }
    let linked = a.projects.filter { $0.kind == .study && $0.tracksChapters != false && $0.book != nil }
    for p in linked {
      let link = p.book!
      if books[link.id] == nil {
        add(
          AtlasBook(
            id: link.id, title: link.title, author: link.author, edition: link.edition ?? "",
            categories: link.categories ?? [], chapters: link.chapters.count,
            totalXP: link.totalXP, scored: true, inCatalog: false))
      }
      var book = books[link.id]!
      let count = p.chapters
      let doneCount = p.done.filter { $0 >= 1 && $0 <= count }.count
      let cleared = count > 0 && doneCount == count
      let candidate: AtlasStatus = cleared ? .cleared : .inProgress
      // Several projects may link one book: keep the furthest one.
      if book.projectID == nil || rank(candidate) > rank(book.status)
        || (candidate == book.status && doneCount > book.done)
      {
        book.status = candidate
        book.projectID = p.id
        book.done = doneCount
        book.next = Self.next(p)
      }
      book.earnedXP += p.chapterXP
      books[link.id] = book
      // XP belongs to the primary field only.
      let primary = link.categories?.first ?? catalog.book(link.id)?.categories.first
      xp += p.chapterXP
      if let primary, catalog.category(primary) != nil {
        pendingXP[primary, default: 0] += p.chapterXP
      } else {
        unplacedXP += p.chapterXP
      }
    }
    roads = catalog.usableRoads.map {
      AtlasRoad(from: $0.from, to: $0.to, kind: $0.kind, why: $0.why ?? "")
    }
    for i in roads.indices {
      let from = books[roads[i].from]!, to = books[roads[i].to]!
      roads[i].ahead = from.status == .cleared && to.status == .unexplored && to.scored
    }
    buildRegions(catalog)
    layout()
  }

  private var pendingXP: [String: Int] = [:]
  private mutating func add(_ b: AtlasBook) {
    books[b.id] = b
    order.append(b.id)
  }
  private func rank(_ s: AtlasStatus) -> Int { s == .cleared ? 2 : s == .inProgress ? 1 : 0 }
  static func next(_ p: Project) -> AtlasStage? {
    let ahead = p.baseline < p.chapters ? ((p.baseline + 1)...p.chapters).first { !p.done.contains($0) } : nil
    guard let n = ahead ?? (1...max(1, p.chapters)).first(where: { !p.done.contains($0) }) else {
      return nil
    }
    return AtlasStage(n: n, name: p.chapterName(n), xp: n > p.baseline ? p.xp(chapter: n) : 0)
  }

  private mutating func buildRegions(_ catalog: Catalog) {
    var placed: Set<String> = []
    var list: [AtlasRegion] = []
    for area in Self.areas {
      for key in area.fields {
        if let c = catalog.category(key) {
          list.append(
            AtlasRegion(
              key: key, en: c.en, ko: c.ko, area: area.key, era: catalog.era(of: key),
              origin: c.origin ?? ""))
          placed.insert(key)
        }
      }
    }
    for c in catalog.categories where !placed.contains(c.key) {
      list.append(
        AtlasRegion(
          key: c.key, en: c.en, ko: c.ko, area: Self.other.key, era: catalog.era(of: c.key),
          origin: c.origin ?? ""))
    }
    let prereqInto = Dictionary(grouping: roads.filter { $0.kind == "prereq" }, by: \.to)
    for i in list.indices {
      var r = list[i]
      var chapters = 0, finished = 0
      for id in order {
        let b = books[id]!
        guard b.categories.contains(r.key) else { continue }
        r.members.append(id)
        if b.primary == r.key { r.settled.append(id) }
        switch b.status {
        case .cleared: r.cleared += 1
        case .inProgress: r.inProgress += 1
        case .unexplored: r.unexplored += 1
        }
        if b.scored {
          r.scored += 1
          chapters += b.chapters
          finished += min(b.done, b.chapters)
        }
      }
      r.progress = chapters > 0 ? Double(finished) / Double(chapters) : 0
      r.xp = pendingXP[r.key] ?? 0
      let open = r.members.filter { books[$0]!.status == .unexplored && books[$0]!.scored }
      let kindRank = ["prereq": 0, "next": 1, "bridge": 2]
      var byRoad: [String: Int] = [:]
      for road in roads where road.ahead && open.contains(road.to) {
        byRoad[road.to] = min(byRoad[road.to] ?? 9, kindRank[road.kind] ?? 9)
      }
      if !byRoad.isEmpty {
        r.suggestedByRoad = true
        r.suggestions = byRoad.keys.sorted {
          (byRoad[$0]!, books[$0]!.totalXP, $0) < (byRoad[$1]!, books[$1]!.totalXP, $1)
        }.prefix(3).map { $0 }
      } else {
        // Fallback: books whose recommended prerequisites are all cleared, lightest first.
        func blocked(_ id: String) -> Int {
          (prereqInto[id] ?? []).contains { books[$0.from]!.status != .cleared } ? 1 : 0
        }
        r.suggestions = open.sorted {
          (blocked($0), books[$0]!.totalXP, $0) < (blocked($1), books[$1]!.totalXP, $1)
        }.prefix(3).map { $0 }
      }
      list[i] = r
    }
    regions = list
  }

  // Settlements: columns by road depth inside the region (prereq/next roads), lighter books first.
  private func columns(_ r: AtlasRegion) -> [[String]] {
    let here = Set(r.settled)
    let inner = roads.filter {
      $0.kind != "bridge" && here.contains($0.from) && here.contains($0.to)
    }
    var depth = Dictionary(uniqueKeysWithValues: r.settled.map { ($0, 0) })
    for _ in 0..<r.settled.count {
      var changed = false
      for road in inner where depth[road.to]! < min(depth[road.from]! + 1, r.settled.count) {
        depth[road.to] = min(depth[road.from]! + 1, r.settled.count)
        changed = true
      }
      if !changed { break }
    }
    var cols: [[String]] = []
    for d in Set(depth.values).sorted() {
      let layer = r.settled.filter { depth[$0] == d }.sorted {
        (books[$0]!.totalXP, $0) < (books[$1]!.totalXP, $1)
      }
      var i = 0
      while i < layer.count {
        cols.append(Array(layer[i..<min(i + Self.maxRows, layer.count)]))
        i += Self.maxRows
      }
    }
    return cols
  }

  private mutating func layout() {
    typealias S = AtlasSummary
    var cols: [String: [[String]]] = [:]
    var size: [String: (w: Double, h: Double)] = [:]
    for r in regions {
      let c = columns(r)
      cols[r.key] = c
      let rows = c.map(\.count).max() ?? 0
      size[r.key] = (
        S.pad * 2 + Double(max(S.minCols, c.count)) * S.cellW,
        S.header + S.pad + Double(max(1, rows)) * S.cellH
      )
    }
    // Regions inside each area: up to three columns; column widths and row heights by maximum.
    let areaList = S.areas + (regions.contains { $0.area == S.other.key } ? [S.other] : [])
    var inside: [String: (w: Double, h: Double, place: [String: AtlasFrame])] = [:]
    for area in areaList {
      let keys = regions.filter { $0.area == area.key }.map(\.key)
      guard !keys.isEmpty else { continue }
      let n = min(3, keys.count)
      var colW = Array(repeating: 0.0, count: n)
      var rowH = Array(repeating: 0.0, count: (keys.count + n - 1) / n)
      for (i, k) in keys.enumerated() {
        colW[i % n] = max(colW[i % n], size[k]!.w)
        rowH[i / n] = max(rowH[i / n], size[k]!.h)
      }
      var place: [String: AtlasFrame] = [:]
      for (i, k) in keys.enumerated() {
        let x = S.areaPad + colW[0..<(i % n)].reduce(0, +) + Double(i % n) * S.gap
        let y = S.areaHeader + rowH[0..<(i / n)].reduce(0, +) + Double(i / n) * S.gap
        place[k] = AtlasFrame(x: x, y: y, w: colW[i % n], h: rowH[i / n])
      }
      inside[area.key] = (
        S.areaPad * 2 + colW.reduce(0, +) + Double(n - 1) * S.gap,
        S.areaHeader + S.areaPad + rowH.reduce(0, +) + Double(rowH.count - 1) * S.gap, place
      )
    }
    // Areas on a fixed grid of the map.
    let used = areaList.filter { inside[$0.key] != nil }
    let ncol = (used.map(\.col).max() ?? 0) + 1, nrow = (used.map(\.row).max() ?? 0) + 1
    var colW = Array(repeating: 0.0, count: ncol), rowH = Array(repeating: 0.0, count: nrow)
    for area in used {
      colW[area.col] = max(colW[area.col], inside[area.key]!.w)
      rowH[area.row] = max(rowH[area.row], inside[area.key]!.h)
    }
    areaFrames = []
    for area in used {
      let x = S.margin + colW[0..<area.col].reduce(0, +) + Double(area.col) * S.areaGap
      let y = S.top + rowH[0..<area.row].reduce(0, +) + Double(area.row) * S.areaGap
      let box = inside[area.key]!
      areaFrames.append((area, AtlasFrame(x: x, y: y, w: box.w, h: box.h)))
      for i in regions.indices where regions[i].area == area.key {
        var f = box.place[regions[i].key]!
        f.x += x
        f.y += y
        regions[i].frame = f
        // Spread columns over the region's width and each column's books over its height.
        let columns = cols[regions[i].key]!
        for (c, column) in columns.enumerated() {
          for (row, id) in column.enumerated() {
            let across = ((2 * Double(c) + 1) * (f.w - 2 * S.pad) / (2 * Double(columns.count))).rounded(.down)
            let down = ((2 * Double(row) + 1) * (f.h - S.header - S.pad) / (2 * Double(column.count))).rounded(.down)
            books[id]!.x = f.x + S.pad + across + (row % 2 == 0 ? -8 : 8)
            books[id]!.y = f.y + S.header + down + 8
          }
        }
      }
    }
    width = S.margin * 2 + colW.reduce(0, +) + Double(max(0, ncol - 1)) * S.areaGap
    height = S.top + S.margin + rowH.reduce(0, +) + Double(max(0, nrow - 1)) * S.areaGap
  }

  func region(_ key: String) -> AtlasRegion? { regions.first { $0.key == key } }
  // Roads drawn on the map: both ends must be settled somewhere.
  var drawnRoads: [AtlasRoad] {
    let settled = Set(regions.flatMap(\.settled))
    return roads.filter { settled.contains($0.from) && settled.contains($0.to) }
  }
}
