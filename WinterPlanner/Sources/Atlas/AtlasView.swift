import SwiftUI

// The Atlas home page: a zoomable medieval map of fields, books and roads, with a side panel
// for the selected region or book. Data comes from AtlasSummary (Core).
struct AtlasView: View {
  @EnvironmentObject var store: Store
  @EnvironmentObject var nav: Navigation
  @Environment(\.colorScheme) private var scheme
  @AppStorage("atlasZoom") private var zoom = 0.55
  @LocalState private var gestureZoom = 1.0
  @LocalState private var region: String?
  @LocalState private var book: String?
  @LocalState private var starting: CatalogBook?

  var body: some View {
    if let catalog = Catalog.bundled {
      let map = AtlasSummary(store.data, catalog: catalog)
      let ink = AtlasPalette.of(scheme)
      VStack(spacing: 0) {
        header(map)
        Divider()
        HStack(spacing: 0) {
          ScrollView([.horizontal, .vertical]) {
            let scale = min(2.0, max(0.2, zoom * gestureZoom))
            AtlasMapView(
              map: map, ink: ink, selectedRegion: region, selectedBook: book,
              onRegion: { key in
                region = key
                book = nil
              },
              onBook: { id in book = id }
            )
            .frame(width: map.width, height: map.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: map.width * scale, height: map.height * scale, alignment: .topLeading)
          }.background(ink.sea)
            .gesture(
              MagnifyGesture()
                .onChanged { gestureZoom = $0.magnification }
                .onEnded { v in
                  zoom = min(2.0, max(0.2, zoom * v.magnification))
                  gestureZoom = 1
                })
          if region != nil || book != nil {
            Divider()
            AtlasDetail(
              map: map, catalog: catalog, region: $region, book: $book,
              start: { starting = $0 }, open: open
            ).frame(width: 360)
          }
        }
      }.sheet(item: $starting) { b in
        TextbookPicker(catalog: catalog, book: b.id) { choice in
          var p = Project()
          do {
            try p.apply(choice, catalog: catalog)
          } catch {
            return error.localizedDescription
          }
          if store.change({ $0.projects.append(p) }) { return nil }
          let message = store.message ?? "Save failed"
          store.message = nil
          return message
        }
      }
    } else {
      ContentUnavailableView(
        "Textbook catalog unavailable", systemImage: "map",
        description: Text("Reinstall Math Atlas to restore the bundled catalog."))
    }
  }

  private func header(_ map: AtlasSummary) -> some View {
    let xp = Achievement(store.data)
    let cleared = map.books.values.filter { $0.status == .cleared }.count
    let going = map.books.values.filter { $0.status == .inProgress }.count
    return HStack(spacing: 14) {
      Text("Level \(xp.level)").font(.system(size: 17, weight: .semibold, design: .serif))
      Text("\(xp.total) XP").monospacedDigit()
      ProgressView(value: Double(xp.within), total: Double(xp.needed)).frame(width: 90)
      Text("\(cleared) books cleared · \(going) in progress").foregroundStyle(.secondary)
      Spacer()
      Button {
        zoom = max(0.2, zoom / 1.25)
      } label: {
        Image(systemName: "minus.magnifyingglass")
      }.help("Zoom out")
      Button {
        zoom = min(2.0, zoom * 1.25)
      } label: {
        Image(systemName: "plus.magnifyingglass")
      }.help("Zoom in")
      Button("Fit") { zoom = 0.3 }.help("Show the whole map")
    }.buttonStyle(.borderless).padding(.horizontal, 18).padding(.vertical, 8)
  }

  private func open(_ id: UUID) {
    if let p = store.data.projects.first(where: { $0.id == id }) { nav.sheet = .project(p) }
  }
}

struct AtlasMapView: View {
  let map: AtlasSummary
  let ink: AtlasPalette
  let selectedRegion: String?, selectedBook: String?
  let onRegion: (String) -> Void
  let onBook: (String) -> Void

  var body: some View {
    ZStack(alignment: .topLeading) {
      Canvas { ctx, size in draw(&ctx, size) }
      ForEach(map.regions) { r in
        Rectangle().fill(Color.clear).contentShape(Rectangle())
          .frame(width: r.frame.w, height: r.frame.h)
          .position(x: r.frame.x + r.frame.w / 2, y: r.frame.y + r.frame.h / 2)
          .onTapGesture { onRegion(r.key) }
          .help(r.en + " · " + r.ko)
      }
      ForEach(map.regions) { r in
        ForEach(r.settled, id: \.self) { id in
          let b = map.books[id]!
          SettlementView(book: b, era: r.era?.key, ink: ink, selected: selectedBook == id)
            .position(x: b.x, y: b.y)
            .onTapGesture { onBook(id) }
        }
      }
    }
  }

  private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
    let all = CGRect(origin: .zero, size: size)
    // Sea margins with wave strokes, then the parchment sheet.
    ctx.fill(Path(all), with: .color(ink.sea))
    var waves = Path()
    var wy = 18.0
    while wy < size.height {
      var wx = 12.0 + (Int(wy) % 36 == 0 ? 0 : 18)
      while wx < size.width {
        waves.move(to: CGPoint(x: wx, y: wy))
        waves.addQuadCurve(to: CGPoint(x: wx + 16, y: wy), control: CGPoint(x: wx + 8, y: wy - 5))
        wx += 46
      }
      wy += 18
    }
    ctx.stroke(waves, with: .color(ink.faint.opacity(0.35)), lineWidth: 0.8)
    let sheet = all.insetBy(dx: 26, dy: 26)
    ctx.fill(
      Path(roundedRect: sheet, cornerRadius: 10),
      with: .radialGradient(
        Gradient(colors: [ink.paper, ink.paperDeep]),
        center: CGPoint(x: sheet.midX, y: sheet.midY), startRadius: 80,
        endRadius: max(sheet.width, sheet.height) * 0.75))
    // Paper grain: deterministic speckles and fibres.
    var seed: UInt64 = 0x9E37_79B9
    func rnd() -> Double {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(seed >> 33) / Double(1 << 31)
    }
    var grain = Path()
    for _ in 0..<Int(sheet.width * sheet.height / 900) {
      let p = CGPoint(x: sheet.minX + rnd() * sheet.width, y: sheet.minY + rnd() * sheet.height)
      grain.addEllipse(in: CGRect(x: p.x, y: p.y, width: 1.2, height: 1.2))
    }
    ctx.fill(grain, with: .color(ink.faint.opacity(0.12)))
    ctx.stroke(Path(roundedRect: sheet, cornerRadius: 10), with: .color(ink.ink.opacity(0.7)), lineWidth: 2)
    ctx.stroke(
      Path(roundedRect: sheet.insetBy(dx: 7, dy: 7), cornerRadius: 6), with: .color(ink.ink.opacity(0.5)),
      lineWidth: 0.8)
    cartouche(&ctx, CGRect(x: sheet.minX + 40, y: sheet.minY + 24, width: 380, height: 70))
    compass(&ctx, CGPoint(x: sheet.maxX - 80, y: sheet.minY + 62), 44)
    // Areas.
    for (area, f) in map.areaFrames {
      ctx.draw(
        Text(area.en + "  ·  " + area.ko).font(.system(size: 20, weight: .semibold, design: .serif).smallCaps())
          .foregroundColor(ink.ink.opacity(0.85)),
        at: CGPoint(x: f.x + 18, y: f.y + 20), anchor: .leading)
    }
    // Regions in their era's dress.
    for r in map.regions {
      let rect = CGRect(x: r.frame.x, y: r.frame.y, width: r.frame.w, height: r.frame.h)
      let era = r.era?.key
      let shape =
        era == "belle-epoque" ? Path(roundedRect: rect.insetBy(dx: 3, dy: 3), cornerRadius: 22) : Path(rect)
      ctx.fill(shape, with: .color(AtlasEra.tint(era).opacity(0.10 + 0.22 * r.progress)))
      let selected = r.key == selectedRegion
      ctx.stroke(
        AtlasEra.border(era, rect), with: .color((selected ? ink.ahead : ink.ink).opacity(0.75)),
        lineWidth: AtlasEra.borderWidth(era) * (selected ? 1.8 : 1))
      let title = Text(AtlasEra.text(era, r.en)).font(AtlasEra.label(era, size: 15))
        .foregroundColor(ink.ink)
      ctx.draw(title, at: CGPoint(x: rect.minX + 14, y: rect.minY + 20), anchor: .leading)
      let line =
        "\(r.ko) · \(r.members.count) books · \(r.cleared) cleared · \(r.xp) XP"
      ctx.draw(
        Text(line).font(.system(size: 10, design: .serif)).foregroundColor(ink.faint),
        at: CGPoint(x: rect.minX + 14, y: rect.minY + 36), anchor: .leading)
      // Progress as a thin ink bar on the right of the header.
      let bar = CGRect(x: rect.maxX - 70, y: rect.minY + 14, width: 54, height: 5)
      ctx.stroke(Path(bar), with: .color(ink.ink.opacity(0.6)), lineWidth: 0.7)
      ctx.fill(
        Path(CGRect(x: bar.minX, y: bar.minY, width: bar.width * r.progress, height: bar.height)),
        with: .color(ink.ink.opacity(0.7)))
    }
    // Roads: curved dashed ink paths; the road ahead is drawn bold in red-gold.
    for road in map.drawnRoads {
      let a = map.books[road.from]!, b = map.books[road.to]!
      let p0 = CGPoint(x: a.x, y: a.y + 6), p1 = CGPoint(x: b.x, y: b.y + 6)
      let dx = p1.x - p0.x, dy = p1.y - p0.y
      let bend = road.kind == "bridge" ? 0.25 : 0.12
      let c = CGPoint(x: (p0.x + p1.x) / 2 - dy * bend, y: (p0.y + p1.y) / 2 + dx * bend)
      var path = Path()
      path.move(to: p0)
      path.addQuadCurve(to: p1, control: c)
      let dash: [CGFloat] = road.kind == "prereq" ? [7, 4] : road.kind == "next" ? [4, 4] : [1.5, 4]
      if road.ahead {
        ctx.stroke(path, with: .color(ink.ahead.opacity(0.25)), lineWidth: 7)
        ctx.stroke(path, with: .color(ink.ahead), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [8, 4]))
      } else {
        ctx.stroke(
          path, with: .color(ink.ink.opacity(road.kind == "bridge" ? 0.45 : 0.6)),
          style: StrokeStyle(lineWidth: road.kind == "prereq" ? 1.4 : 1.0, lineCap: .round, dash: dash))
      }
    }
  }

  private func cartouche(_ ctx: inout GraphicsContext, _ r: CGRect) {
    var scroll = Path()
    scroll.addRoundedRect(in: r, cornerSize: CGSize(width: 14, height: 14))
    scroll.move(to: CGPoint(x: r.minX, y: r.midY))
    scroll.addCurve(
      to: CGPoint(x: r.minX - 18, y: r.maxY), control1: CGPoint(x: r.minX - 22, y: r.midY),
      control2: CGPoint(x: r.minX - 4, y: r.maxY + 10))
    scroll.move(to: CGPoint(x: r.maxX, y: r.midY))
    scroll.addCurve(
      to: CGPoint(x: r.maxX + 18, y: r.minY), control1: CGPoint(x: r.maxX + 22, y: r.midY),
      control2: CGPoint(x: r.maxX + 4, y: r.minY - 10))
    ctx.fill(Path(roundedRect: r, cornerRadius: 14), with: .color(ink.paper))
    ctx.stroke(scroll, with: .color(ink.ink), lineWidth: 1.6)
    ctx.stroke(
      Path(roundedRect: r.insetBy(dx: 5, dy: 5), cornerRadius: 10), with: .color(ink.ink.opacity(0.5)),
      lineWidth: 0.7)
    ctx.draw(
      Text("Math Atlas").font(.system(size: 34, weight: .semibold, design: .serif).smallCaps())
        .foregroundColor(ink.ink), at: CGPoint(x: r.midX, y: r.midY - 6))
    ctx.draw(
      Text("수학 전공서 지도").font(.system(size: 12, design: .serif)).foregroundColor(ink.faint),
      at: CGPoint(x: r.midX, y: r.maxY - 13))
  }

  private func compass(_ ctx: inout GraphicsContext, _ c: CGPoint, _ size: Double) {
    var star = Path()
    for i in 0..<8 {
      let angle = Double(i) * .pi / 4 - .pi / 2
      let len = i % 2 == 0 ? size : size * 0.55
      let side = angle + .pi / 8, back = angle - .pi / 8
      star.move(to: c)
      star.addLine(to: CGPoint(x: c.x + cos(back) * size * 0.18, y: c.y + sin(back) * size * 0.18))
      star.addLine(to: CGPoint(x: c.x + cos(angle) * len, y: c.y + sin(angle) * len))
      star.addLine(to: CGPoint(x: c.x + cos(side) * size * 0.18, y: c.y + sin(side) * size * 0.18))
      star.closeSubpath()
    }
    ctx.stroke(
      Path(ellipseIn: CGRect(x: c.x - size * 0.7, y: c.y - size * 0.7, width: size * 1.4, height: size * 1.4)),
      with: .color(ink.ink.opacity(0.6)), lineWidth: 0.8)
    ctx.fill(star, with: .color(ink.paperDeep))
    ctx.stroke(star, with: .color(ink.ink), lineWidth: 1)
    ctx.draw(
      Text("N").font(.system(size: 13, weight: .bold, design: .serif)).foregroundColor(ink.ink),
      at: CGPoint(x: c.x, y: c.y - size - 9))
  }
}

struct SettlementView: View {
  let book: AtlasBook
  let era: String?
  let ink: AtlasPalette
  let selected: Bool
  var body: some View {
    let side = [20.0, 22.0, 26.0, 31.0, 36.0][book.tier]
    VStack(spacing: 2) {
      ZStack {
        SettlementIcon(era: era, ruin: !book.scored).fill(ink.paper)
        SettlementIcon(era: era, ruin: !book.scored).stroke(ink.ink, lineWidth: 1.2)
      }.frame(width: side, height: side)
        .overlay(alignment: .topTrailing) {
          if book.status == .cleared {
            ZStack(alignment: .topLeading) {
              Rectangle().fill(ink.ink).frame(width: 1.2, height: 20)
              Banner().fill(ink.banner).frame(width: 13, height: 14).offset(x: 1)
            }.offset(x: 10, y: -14)
          }
        }
        .overlay(alignment: .topLeading) {
          if book.status == .inProgress {
            Circle().stroke(ink.marker, lineWidth: 2.4).frame(width: 12, height: 12)
              .overlay(Circle().fill(ink.marker).frame(width: 4, height: 4)).offset(x: -10, y: -6)
          }
        }
      Text(book.title).font(.system(size: 10, weight: book.status == .unexplored ? .regular : .semibold, design: .serif))
        .foregroundStyle(ink.ink).multilineTextAlignment(.center).lineLimit(2).frame(width: 132)
    }.padding(3)
      .background(selected ? ink.ahead.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
      .opacity(book.status == .unexplored ? (book.scored ? 0.55 : 0.4) : 1)
      .contentShape(Rectangle())
      .help(book.title + " · " + book.author)
  }
}

struct AtlasDetail: View {
  let map: AtlasSummary
  let catalog: Catalog
  @Binding var region: String?
  @Binding var book: String?
  let start: (CatalogBook) -> Void
  let open: (UUID) -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          if book != nil && region != nil {
            Button("Back") { book = nil }.buttonStyle(.borderless)
          }
          Spacer()
          Button {
            region = nil
            book = nil
          } label: {
            Image(systemName: "xmark")
          }.buttonStyle(.borderless).help("Close")
        }
        if let id = book, let b = map.books[id] {
          bookCard(b)
        } else if let key = region, let r = map.region(key) {
          regionCard(r)
        }
      }.padding(16)
    }
  }

  private func row(_ b: AtlasBook, _ detail: String) -> some View {
    Button {
      book = b.id
    } label: {
      VStack(alignment: .leading, spacing: 1) {
        Text(b.title).font(.system(size: 13, weight: .medium, design: .serif))
        Text(detail).font(.caption).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }

  @ViewBuilder private func regionCard(_ r: AtlasRegion) -> some View {
    Text(r.en).font(AtlasEra.label(r.era?.key, size: 22))
    Text(r.ko).foregroundStyle(.secondary)
    if let era = r.era {
      VStack(alignment: .leading, spacing: 3) {
        Text("\(era.en) · \(era.ko)" + (era.years.map { " · " + $0 } ?? "")).font(.callout.weight(.medium))
        if !r.origin.isEmpty { Text(r.origin).font(.callout) }
        if let style = era.style { Text(style).font(.caption).foregroundStyle(.secondary) }
      }.padding(8).background(AtlasEra.tint(era.key).opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    } else if !r.origin.isEmpty {
      Text(r.origin).font(.callout)
    }
    LabeledContent("Books", value: "\(r.members.count) (\(r.scored) scored)")
    LabeledContent("In progress · cleared", value: "\(r.inProgress) · \(r.cleared)")
    LabeledContent("XP earned here", value: "\(r.xp) XP")
    ProgressView(value: r.progress) { Text("Chapters cleared") }
    let books = r.members.compactMap { map.books[$0] }
    let cleared = books.filter { $0.status == .cleared }
    let going = books.filter { $0.status == .inProgress }
    if !cleared.isEmpty {
      Text("Cleared").font(.headline)
      ForEach(cleared) { b in row(b, "\(b.chapters) chapters · \(b.earnedXP) XP earned") }
    }
    if !going.isEmpty {
      Text("In progress").font(.headline)
      ForEach(going) { b in
        row(b, b.next.map { "Next: \($0.name)" + ($0.xp > 0 ? " · +\($0.xp) XP" : "") } ?? "\(b.done)/\(b.chapters) chapters")
      }
    }
    if !r.suggestions.isEmpty {
      Text("Suggested next").font(.headline)
      Text(r.suggestedByRoad ? "Suggestion: roads lead here from books you cleared." : "Suggestion: lighter books whose prerequisites are met come first.")
        .font(.caption).foregroundStyle(.secondary)
      ForEach(r.suggestions.compactMap { map.books[$0] }) { b in
        HStack {
          row(b, "\(b.chapters) chapters · \(b.totalXP) XP")
          if let c = catalog.book(b.id) { Button("Start") { start(c) } }
        }
      }
    }
    let unexplored = books.filter { $0.status == .unexplored }
    if !unexplored.isEmpty {
      Text("Unexplored").font(.headline)
      ForEach(unexplored) { b in
        HStack {
          row(b, b.scored ? "\(b.chapters) chapters · \(b.totalXP) XP" : "Not yet scored")
          if b.scored, let c = catalog.book(b.id) { Button("Start") { start(c) } }
        }
      }
    }
  }

  @ViewBuilder private func bookCard(_ b: AtlasBook) -> some View {
    Text(b.title).font(.system(size: 20, weight: .medium, design: .serif))
    Text([b.author, b.edition].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(.secondary)
    Text(b.categories.compactMap { catalog.category($0) }.map { "\($0.en) (\($0.ko))" }.joined(separator: ", "))
      .font(.caption).foregroundStyle(.secondary)
    switch b.status {
    case .cleared: Label("Cleared · \(b.earnedXP) XP earned", systemImage: "flag.fill")
    case .inProgress:
      Label(
        "In progress · \(b.done)/\(b.chapters) chapters" + (b.next.map { " · next \($0.name)" } ?? ""),
        systemImage: "mappin.circle")
    case .unexplored: Label(b.scored ? "Unexplored" : "Not yet scored", systemImage: "circle.dashed")
    }
    HStack {
      if let pid = b.projectID {
        Button("Open project") { open(pid) }
      } else if b.scored, let c = catalog.book(b.id) {
        Button("Start") { start(c) }.buttonStyle(.borderedProminent).tint(Ink.green)
      }
    }
    let ins = map.roads.filter { $0.to == b.id }, outs = map.roads.filter { $0.from == b.id }
    if !ins.isEmpty || !outs.isEmpty {
      Text("Roads").font(.headline)
      ForEach(Array((ins + outs).enumerated()), id: \.offset) { item in
        let road = item.element
        let other = map.books[road.from == b.id ? road.to : road.from]
        VStack(alignment: .leading, spacing: 1) {
          Text((road.from == b.id ? "→ " : "← ") + (other?.title ?? "") + " · " + road.kind)
            .font(.callout).foregroundStyle(road.ahead ? Color.red : Color.primary)
          if !road.why.isEmpty { Text(road.why).font(.caption).foregroundStyle(.secondary) }
        }
      }
    }
    if let c = catalog.book(b.id), c.scored {
      Text("Stages").font(.headline)
      ForEach(Array(c.ordered.enumerated()), id: \.offset) { item in
        HStack {
          Text((item.element.label.isEmpty ? "\(item.offset + 1)" : item.element.label) + ". " + item.element.title)
            .lineLimit(2)
          Spacer()
          Text("\(item.element.xp) XP").monospacedDigit().foregroundStyle(.secondary)
        }.font(.callout)
      }
    }
  }
}
