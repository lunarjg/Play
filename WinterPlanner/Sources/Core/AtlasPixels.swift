import Foundation

// Pixel-art rendering of the Atlas map. The map is rasterised on a coarse grid (one dot = 4 layout
// units) into an RGBA buffer that the Mac and the phone scale up with nearest-neighbour sampling.
// Everything is integer arithmetic so Mobile/Index.html (atlasPixels) produces the same bytes;
// core checks compare checksums. Text is not part of the bitmap: labels are drawn by the UI on
// top of the pixel plaques so Korean stays legible.
struct AtlasPixels: Equatable {
  static let dot = 4.0
  let w: Int, h: Int
  var px: [UInt32]

  // MARK: palettes (0xRRGGBB)
  struct Frame {
    let sea: UInt32, wave: UInt32, paper: UInt32, paperDark: UInt32, ink: UInt32, light: UInt32
    let fog: UInt32, road: UInt32, ahead: UInt32, aheadCore: UInt32, banner: UInt32
  }
  static let day = Frame(
    sea: 0x3E7CA6, wave: 0x6FA6CC, paper: 0xE9D7A8, paperDark: 0xC4A870, ink: 0x3A2A1A,
    light: 0xFFF3C8, fog: 0xDDE2E6, road: 0x6A4A2A, ahead: 0xD8341E, aheadCore: 0xFFD860,
    banner: 0xC8302A)
  static let night = Frame(
    sea: 0x172A40, wave: 0x2C4A6A, paper: 0x4C402C, paperDark: 0x362C1E, ink: 0xEAD8AC,
    light: 0x6A5A3E, fog: 0x56606C, road: 0xC8A878, ahead: 0xFF6A40, aheadCore: 0xFFE080,
    banner: 0xE8503A)
  // Era palettes: land, land2, land3, border1, border2, main, shade, accent (8 colours each).
  static let eras: [String: [UInt32]] = [
    "": [0x8DB255, 0x7AA04A, 0x5E8A3A, 0x3A2A1A, 0xC4A870, 0xB8B0A0, 0x7A7268, 0x8A3A2A],
    "ancient": [0xD9A066, 0xC98A52, 0x9E5A2E, 0x1E1A18, 0xB5532A, 0xF0E6D2, 0xB8A890, 0x1E1A18],
    "early-modern": [0xC8B08A, 0xB89C74, 0x8A6E48, 0x4A3420, 0xC8A040, 0xD8C8A8, 0x9A8466, 0x5A8A70],
    "c19": [0x9AA89E, 0x87968C, 0x5E6E78, 0x3C4650, 0xA0503A, 0xA0503A, 0x6E3426, 0x4A5A6A],
    "belle-epoque": [0xA8B884, 0x98AA74, 0x6E8A50, 0x4E6E40, 0xC8A848, 0xE8DCB8, 0xB0A07A, 0x5A8A6A],
    "mid-c20": [0xE4E0D4, 0xD6D2C6, 0x9A968C, 0x2C5AA0, 0xC8402C, 0xC8C8C0, 0x6A6A70, 0xE8B830],
  ]

  // MARK: sprites ('.' clear, k border1/ink, m main, s shade, a accent, R banner)
  static let buildings: [String: [String]] = [
    "ancient": [
      ".....kk.....", "...kkaakk...", ".kkaaaaaakk.", "kkkkkkkkkkkk", ".ms.ms.ms.ms",
      ".ms.ms.ms.ms", ".ms.ms.ms.ms", ".ms.ms.ms.ms", "kkkkkkkkkkkk", "mmmmmmmmmmmm",
    ],
    "early-modern": [
      "....kkkk...k", "...kaaaak.k.", "..kaaaaaak..", "..kaaaaaak..", ".kkkkkkkkkk.",
      ".kmmmmmmmmk.", ".kmmkmmkmmk.", ".kmmkmmkmmk.", ".kmmmmmmmmk.", "kkkkkkkkkkkk",
    ],
    "c19": [
      ".....kk.....", ".....aa.....", "....kaak....", "....kmmk....", ".kkkkmmkkkk.",
      ".kmmmmmmmmk.", ".kmkmkmkmmk.", ".kmsmsmsmsk.", ".kmmmkkmmmk.", "kkkkkkkkkkkk",
    ],
    "belle-epoque": [
      "....kkkk....", "..kkaaaakk..", ".kaaaaaaaak.", "kaaaaaaaaaak", "kkkkkkkkkkkk",
      "kmmsmmmmsmmk", "kmmsmkkmsmmk", "kmmsmkkmsmmk", "kmmmmkkmmmmk", "kkkkkkkkkkkk",
    ],
    "mid-c20": [
      "kkkkkkkkkk..", "kmmmmmmmmk..", "kasasasask..", "kmmmmmmmmkkk", "kasasasaskak",
      "kmmmmmmmmkmk", "kasasasaskak", "kmmmmmmmmkmk", "kmmmkkmmmkmk", "kkkkkkkkkkkk",
    ],
    "": [
      "k.k.k..k.k.k", "kkkkk..kkkkk", "kmmmk..kmmmk", "kmskkkkkksmk", "kmmmmmmmmmmk",
      "kmmmmaammmmk", "kmsmmaammsmk", "kmmmmkkmmmmk", "kmmmmkkmmmmk", "kkkkkkkkkkkk",
    ],
  ]
  static let hut = ["..kkk..", ".kaaak.", "kaaaaak", ".kmmmk.", ".kmkmk.", ".kkkkk."]
  static let tower = [
    "k.k.k", "kkkkk", "kmmmk", "kmkmk", "kmmmk", "kmmmk", "kmkmk", "kmmmk", "kmmmk", "kmmmk", "kmmmk",
    "kkkkk",
  ]
  static let ruin = ["k.........", "kk....k...", "ks...kk...", "ks..kssk..", "kss.kssk.k", "kkkkkkkkkk"]
  static let flag = ["kRRRR.", "kRRRRR", "kRRRR.", "k.....", "k.....", "k.....", "k.....", "k....."]
  static let compass = [
    ".......k.......", ".......k.......", "......kak......", "......kak......", "...k..kak..k...",
    "....kkkakkk....", "....kaaaaak....", "kkkkaaakaaakkkk", "....kaaaaak....", "....kkkakkk....",
    "...k..kak..k...", "......kak......", "......kak......", ".......k.......", ".......k.......",
  ]
  // 5x7 capitals for the cartouche.
  static let glyphs: [Character: [String]] = [
    "M": ["k...k", "kk.kk", "k.k.k", "k.k.k", "k...k", "k...k", "k...k"],
    "A": [".kkk.", "k...k", "k...k", "kkkkk", "k...k", "k...k", "k...k"],
    "T": ["kkkkk", "..k..", "..k..", "..k..", "..k..", "..k..", "..k.."],
    "H": ["k...k", "k...k", "k...k", "kkkkk", "k...k", "k...k", "k...k"],
    "L": ["k....", "k....", "k....", "k....", "k....", "k....", "kkkkk"],
    "S": [".kkkk", "k....", "k....", ".kkk.", "....k", "....k", "kkkk."],
    "N": ["k...k", "kk..k", "k.k.k", "k..kk", "k...k", "k...k", "k...k"],
  ]

  // MARK: primitives
  init(w: Int, h: Int, fill: UInt32) {
    self.w = w
    self.h = h
    px = Array(repeating: fill, count: w * h)
  }
  static func d(_ v: Double) -> Int { Int((v / dot).rounded(.down)) }
  static func hash(_ x: Int, _ y: Int) -> UInt32 {
    var v = UInt32(truncatingIfNeeded: x) &* 374_761_393 ^ UInt32(truncatingIfNeeded: y) &* 668_265_263
    v = (v ^ (v >> 13)) &* 1_274_126_177
    return v ^ (v >> 16)
  }
  static func mix(_ a: UInt32, _ b: UInt32) -> UInt32 {
    let r = ((a >> 16 & 255) + (b >> 16 & 255)) >> 1, g = ((a >> 8 & 255) + (b >> 8 & 255)) >> 1
    let bl = ((a & 255) + (b & 255)) >> 1
    return r << 16 | g << 8 | bl
  }
  static func dim(_ c: UInt32) -> UInt32 {
    // Night: two thirds of the colour plus one third of a deep blue.
    let t: UInt32 = 0x101820
    let r = ((c >> 16 & 255) * 2 + (t >> 16 & 255)) / 3, g = ((c >> 8 & 255) * 2 + (t >> 8 & 255)) / 3
    let b = ((c & 255) * 2 + (t & 255)) / 3
    return r << 16 | g << 8 | b
  }
  mutating func set(_ x: Int, _ y: Int, _ c: UInt32) {
    if x >= 0 && y >= 0 && x < w && y < h { px[y * w + x] = c }
  }
  mutating func rect(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int, _ c: UInt32) {
    for yy in max(0, y)..<max(max(0, y), min(h, y + rh)) {
      for xx in max(0, x)..<max(max(0, x), min(w, x + rw)) { px[yy * w + xx] = c }
    }
  }
  mutating func outline(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int, _ c: UInt32) {
    rect(x, y, rw, 1, c)
    rect(x, y + rh - 1, rw, 1, c)
    rect(x, y, 1, rh, c)
    rect(x + rw - 1, y, 1, rh, c)
  }
  mutating func sprite(
    _ rows: [String], _ x: Int, _ y: Int, _ colors: [Character: UInt32], scale: Int = 1,
    fog: UInt32? = nil
  ) {
    for (j, row) in rows.enumerated() {
      for (i, ch) in row.enumerated() {
        guard var c = colors[ch] else { continue }
        if let fog, ch != "k" { c = Self.mix(c, fog) }
        rect(x + i * scale, y + j * scale, scale, scale, c)
      }
    }
  }

  // MARK: map
  static let signpost = ["kkkkk", "kaaak", "kkkkk", "..k..", "..k..", "..k.."]
  static let padlock = ["..kkk..", ".k...k.", ".k...k.", "kkkkkkk", "kaaaaak", "kaakaak", "kaakaak", "kkkkkkk"]
  // `locked` fields (see AtlasProgress) lie under fog with a padlock tile in the middle.
  static func render(
    _ map: AtlasSummary, night: Bool, routes: AtlasRoutes? = nil, locked: Set<String> = []
  ) -> AtlasPixels {
    let routes = routes ?? AtlasRoutes(map)
    let f = night ? Self.night : Self.day
    let W = d(map.width), H = d(map.height)
    var p = AtlasPixels(w: W, h: H, fill: f.sea)
    // Sea with staggered waves.
    var y = 3
    while y < H {
      var x = ((y / 6) % 2) * 6
      while x < W {
        p.rect(x, y, 3, 1, f.wave)
        p.set(x + 3, y - 1, f.wave)
        x += 12
      }
      y += 6
    }
    // Parchment sheet with grain and a pixel border.
    let sx = 6, sy = 6, sw = W - 12, sh = H - 12
    p.rect(sx, sy, sw, sh, f.paper)
    for yy in sy..<(sy + sh) {
      for xx in sx..<(sx + sw) where hash(xx, yy) % 23 == 0 { p.px[yy * W + xx] = f.paperDark }
    }
    p.outline(sx, sy, sw, sh, f.ink)
    p.outline(sx + 1, sy + 1, sw - 2, sh - 2, f.paperDark)
    p.outline(sx + 2, sy + 2, sw - 4, sh - 4, f.paperDark)
    p.outline(sx + 3, sy + 3, sw - 6, sh - 6, f.ink)
    for (cx, cy) in [(sx, sy), (sx + sw - 5, sy), (sx, sy + sh - 5), (sx + sw - 5, sy + sh - 5)] {
      p.rect(cx, cy, 5, 5, f.ink)
      p.rect(cx + 1, cy + 1, 3, 3, f.paperDark)
      p.set(cx + 2, cy + 2, f.light)
    }
    // Cartouche banner with the pixel title, centred at the top.
    let title = "MATH ATLAS"
    let tw = title.count * 12 - 2, cw = tw + 24, cx = W / 2 - cw / 2, cy = 9
    p.rect(cx - 6, cy + 6, 8, 10, f.paperDark)
    p.rect(cx + cw - 2, cy + 6, 8, 10, f.paperDark)
    p.outline(cx - 6, cy + 6, 8, 10, f.ink)
    p.outline(cx + cw - 2, cy + 6, 8, 10, f.ink)
    p.rect(cx, cy, cw, 22, f.light)
    p.outline(cx, cy, cw, 22, f.ink)
    p.outline(cx + 2, cy + 2, cw - 4, 18, f.paperDark)
    var gx = cx + 12
    for ch in title {
      if let g = glyphs[ch] { p.sprite(g, gx, cy + 3, ["k": f.ink], scale: 2) }
      gx += 12
    }
    // Compass rose.
    let kx = W - 34, ky = 10
    p.sprite(compass, kx, ky, ["k": f.ink, "a": f.light])
    p.sprite(glyphs["N"]!, kx + 5, ky - 1 - 7, ["k": f.ink])
    // Area plaques (text drawn by the UI).
    for (_, af) in map.areaFrames {
      let ax = d(af.x), ay = d(af.y)
      p.rect(ax + 2, ay + 2, 3, 3, f.ink)
      p.rect(ax + 6, ay + 9, max(4, d(af.w) - 12), 1, f.paperDark)
    }
    // Regions: era terrain, border tiles, header plaque and progress bar.
    for r in map.regions {
      let key = r.era?.key ?? ""
      let pal = (eras[key] ?? eras[""]!).map { night ? dim($0) : $0 }
      let x0 = d(r.frame.x), y0 = d(r.frame.y), rw = d(r.frame.w), rh = d(r.frame.h)
      p.rect(x0, y0, rw, rh, pal[0])
      var ty = y0
      while ty < y0 + rh {
        var tx = x0
        while tx < x0 + rw {
          let v = hash(tx, ty)
          if v % 5 == 0 {
            p.set(tx + 3, ty + 4, pal[1])
            p.set(tx + 4, ty + 4, pal[1])
            p.set(tx + 4, ty + 3, pal[2])
          } else if v % 7 == 0 {
            p.set(tx + 2, ty + 2, pal[2])
          }
          tx += 8
        }
        ty += 8
      }
      p.border(key, x0, y0, rw, rh, pal)
      p.rect(x0 + 3, y0 + 3, rw - 6, 9, night ? f.paper : f.light)
      p.outline(x0 + 3, y0 + 3, rw - 6, 9, pal[3])
      let bx = x0 + rw - 19
      p.outline(bx, y0 + 5, 14, 4, f.ink)
      p.rect(bx + 1, y0 + 6, Int((12 * r.progress).rounded(.down)), 2, pal[4])
    }
    // Roads keep clear of settlements and of the name plaque under each one.
    var clear = [Bool](repeating: false, count: W * H)
    for r in map.regions {
      for id in r.settled {
        let b = map.books[id]!
        let x = d(b.x), base = d(b.y) + 3
        let hw = max([5, 4, 10, 14, 13][min(4, b.tier)], b.status == .cleared ? 13 : 0) + 2
        let top = base - [6, 6, 10, 10, 12][min(4, b.tier)] - 5
        for yy in max(0, top)..<min(H, base + 10) {
          let half = yy > base + 1 ? 19 : hw
          for xx in max(0, x - half)..<min(W, x + half + 1) { clear[yy * W + xx] = true }
        }
      }
    }
    func open(_ x: Int, _ y: Int) -> Bool { x < 0 || y < 0 || x >= W || y >= H || !clear[y * W + x] }
    // Roads inside a region: dotted tile paths (across, down, across).
    for road in map.drawnRoads where routes.region[road.from] == routes.region[road.to] {
      let a = map.books[road.from]!, b = map.books[road.to]!
      let x1 = d(a.x), y1 = d(a.y) + 3, x2 = d(b.x), y2 = d(b.y) + 3, mx = (x1 + x2) / 2
      var pts: [(Int, Int)] = []
      func run(_ fx: Int, _ fy: Int, _ tx: Int, _ ty: Int) {
        let n = max(abs(tx - fx), abs(ty - fy))
        for i in 0..<max(1, n) {
          pts.append((fx + (tx - fx) * i / max(1, n), fy + (ty - fy) * i / max(1, n)))
        }
      }
      run(x1, y1, mx, y1)
      run(mx, y1, mx, y2)
      run(mx, y2, x2, y2)
      let step = road.ahead ? 3 : road.kind == "prereq" ? 3 : 4
      for (i, pt) in pts.enumerated() where i % step == 0 && open(pt.0, pt.1) {
        if road.ahead {
          p.rect(pt.0 - 1, pt.1 - 1, 3, 3, f.ahead)
          p.set(pt.0, pt.1, f.aheadCore)
        } else {
          p.rect(pt.0, pt.1, 2, 2, f.road)
        }
      }
    }
    // Roads between regions: bundled trunks along the gaps, lighter than local roads, with a
    // signpost at each gate and a short stub from each book towards its gate.
    let trunkColor = mix(f.road, f.paper)
    for t in routes.trunks {
      for (i, cell) in t.cells.enumerated() {
        let x = (cell % routes.cols) * 4 + 1, y = (cell / routes.cols) * 4 + 1
        if t.ahead {
          p.rect(x, y, 2, 2, f.ahead)
          if i % 2 == 0 { p.set(x, y, f.aheadCore) }
        } else if i % 2 == 0 {
          p.rect(x, y, 2, 2, trunkColor)
        }
      }
    }
    for s in routes.stubs {
      var drawn = 0, i = 1
      while drawn < 3 && i <= 12 {
        let x = s.x + s.dx * i * 3, y = s.y + s.dy * i * 3
        if open(x, y) {
          p.rect(x, y, 2, 2, s.ahead ? f.ahead : trunkColor)
          drawn += 1
        }
        i += 1
      }
    }
    for g in routes.gates {
      p.sprite(signpost, g.x - 2, g.y - 5, ["k": f.ink, "a": f.light])
    }
    // Settlements: hut, village, town or castle in the era's style; fog over unexplored books.
    for r in map.regions {
      let key = r.era?.key ?? ""
      let pal = (eras[key] ?? eras[""]!).map { night ? dim($0) : $0 }
      let colors: [Character: UInt32] = ["k": pal[3], "m": pal[5], "s": pal[6], "a": pal[7], "R": f.banner]
      for id in r.settled {
        let b = map.books[id]!
        let x = d(b.x), base = d(b.y) + 3
        let fogged = b.status == .unexplored ? f.fog : nil
        let building = buildings[key] ?? buildings[""]!
        var top = base
        switch b.tier {
        case 0:
          p.sprite(ruin, x - 5, base - 6, colors, fog: f.fog)
          top = base - 6
        case 1:
          p.sprite(hut, x - 3, base - 6, colors, fog: fogged)
          top = base - 6
        case 2:
          p.sprite(building, x - 10, base - 10, colors, fog: fogged)
          p.sprite(hut, x + 3, base - 6, colors, fog: fogged)
          top = base - 10
        case 3:
          p.sprite(hut, x - 14, base - 6, colors, fog: fogged)
          p.sprite(building, x - 6, base - 10, colors, fog: fogged)
          p.sprite(hut, x + 7, base - 6, colors, fog: fogged)
          p.rect(x - 14, base, 28, 1, fogged.map { mix(pal[3], $0) } ?? pal[3])
          top = base - 10
        default:
          p.sprite(tower, x - 11, base - 12, colors, fog: fogged)
          p.sprite(building, x - 6, base - 10, colors, fog: fogged)
          p.sprite(tower, x + 6, base - 12, colors, fog: fogged)
          var cx = x - 13
          while cx < x + 13 {
            p.rect(cx, base - 3, 2, 3, fogged.map { mix(pal[6], $0) } ?? pal[6])
            p.set(cx, base - 4, fogged.map { mix(pal[3], $0) } ?? pal[3])
            cx += 3
          }
          top = base - 12
        }
        if b.status == .cleared { p.sprite(flag, x + 7, top - 3, colors) }
      }
    }
    for r in map.regions where locked.contains(r.key) {
      let x0 = d(r.frame.x), y0 = d(r.frame.y), rw = d(r.frame.w), rh = d(r.frame.h)
      for yy in (y0 + 13)..<(y0 + rh - 1) {
        for xx in (x0 + 1)..<(x0 + rw - 1) where (xx + yy) % 3 == 0 {
          p.set(xx, yy, f.fog)
        }
      }
      let cx = x0 + rw / 2, cy = y0 + 12 + (rh - 12) / 2
      p.rect(cx - 9, cy - 10, 18, 20, f.paper)
      p.outline(cx - 9, cy - 10, 18, 20, f.ink)
      p.sprite(padlock, cx - 7, cy - 8, ["k": f.ink, "a": f.aheadCore], scale: 2)
    }
    return p
  }

  mutating func border(_ era: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ pal: [UInt32]) {
    let k = pal[3], c = pal[4]
    switch era {
    case "ancient":
      // Meander band: a repeating key along the top and bottom edges.
      outline(x, y, w, h, k)
      let key = ["kkkkkk..", "k....k..", "k.kk.k..", "k.k..k..", "k.kkkkkk"]
      var tx = x + 1
      while tx + 8 <= x + w - 1 {
        sprite(key, tx, y + h - 7, ["k": c])
        tx += 8
      }
      rect(x + 1, y + h - 2, w - 2, 1, k)
    case "early-modern":
      outline(x, y, w, h, k)
      outline(x + 1, y + 1, w - 2, h - 2, c)
      for i in stride(from: 2, to: w - 2, by: 3) {
        set(x + i, y + h - 3, k)
        set(x + i + 1, y + h - 4, k)
      }
      for (cx, cy) in [(x + 2, y + h - 7), (x + w - 7, y + h - 7)] {
        sprite([".kkk.", "k...k", "k.k.k", "k..k.", ".k..."], cx, cy, ["k": c])
      }
    case "c19":
      // Brick edge and a railway along the bottom.
      outline(x, y, w, h, k)
      rect(x + 1, y + h - 5, w - 2, 1, k)
      rect(x + 1, y + h - 3, w - 2, 1, k)
      for i in stride(from: 2, to: w - 2, by: 3) { rect(x + i, y + h - 6, 1, 5, c) }
    case "belle-epoque":
      // Stepped vine wave in gold over a green edge.
      outline(x, y, w, h, k)
      let wave = [0, 0, 1, 2, 2, 2, 1, 0]
      for i in 1..<(w - 1) { set(x + i, y + h - 4 + wave[i % 8] - 1, c) }
      for i in stride(from: 4, to: w - 4, by: 16) {
        set(x + i, y + h - 6, k)
        set(x + i + 1, y + h - 6, k)
      }
      for (cx, cy) in [(x, y), (x + w - 3, y), (x, y + h - 3), (x + w - 3, y + h - 3)] {
        rect(cx, cy, 3, 3, pal[0])
        set(cx + 1, cy + 1, c)
      }
    case "mid-c20":
      // Flat primary rule with geometric corner blocks.
      outline(x, y, w, h, k)
      outline(x + 1, y + 1, w - 2, h - 2, k)
      rect(x + 2, y + h - 6, 4, 4, c)
      rect(x + w - 6, y + h - 6, 4, 4, pal[7])
      rect(x + 7, y + h - 4, 6, 2, k)
    default:
      outline(x, y, w, h, k)
      outline(x + 2, y + 2, w - 4, h - 4, c)
    }
  }

  // RGBA bytes (opaque) for images, and a checksum for cross-checking with the phone.
  var rgba: [UInt8] {
    var out = [UInt8](repeating: 255, count: w * h * 4)
    for (i, c) in px.enumerated() {
      out[i * 4] = UInt8(c >> 16 & 255)
      out[i * 4 + 1] = UInt8(c >> 8 & 255)
      out[i * 4 + 2] = UInt8(c & 255)
    }
    return out
  }
  var checksum: UInt32 {
    var v: UInt32 = 2_166_136_261
    for c in px { v = (v ^ c) &* 16_777_619 }
    return v
  }
}

extension AtlasSummary {
  // What lies under a map point (layout units): a settlement near it, else the region around it.
  func hit(_ x: Double, _ y: Double) -> (book: String?, region: String?) {
    var best: (String, Double)?
    for r in regions {
      for id in r.settled {
        let b = books[id]!
        let dx = abs(b.x - x), dy = y - b.y
        if dx <= 60 && dy >= -50 && dy <= 32 {
          let dist = dx + abs(dy)
          if best == nil || dist < best!.1 { best = (id, dist) }
        }
      }
    }
    let region = regions.first {
      x >= $0.frame.x && x < $0.frame.x + $0.frame.w && y >= $0.frame.y && y < $0.frame.y + $0.frame.h
    }
    return (best?.0, region?.key)
  }
}

// Routes for roads between regions on a coarse grid (one cell = 16 units = 4 dots). Region frames
// and gaps lie on this grid, so trunks run along the gaps; crossing a region is allowed but costly,
// and cells already used by a trunk are cheap so parallel roads bundle together.
struct AtlasTrunk: Equatable {
  let a: String, b: String
  var cells: [Int]
  var ahead: Bool
}
struct AtlasGate: Equatable {
  let region: String
  let x: Int, y: Int  // dots
  var targets: [String]
}
struct AtlasStub: Equatable {
  let x: Int, y: Int, dx: Int, dy: Int
  var ahead: Bool
}
struct AtlasRoutes {
  let cols: Int, rows: Int
  var trunks: [AtlasTrunk] = []
  var gates: [AtlasGate] = []
  var stubs: [AtlasStub] = []
  var region: [String: String] = [:]

  init(_ map: AtlasSummary) {
    cols = Int(map.width / 16)
    rows = Int(map.height / 16)
    var frames: [String: (x: Int, y: Int, w: Int, h: Int)] = [:]
    var cost = [Int](repeating: 3, count: cols * rows)
    for r in map.regions {
      let f = (x: Int(r.frame.x / 16), y: Int(r.frame.y / 16), w: Int(r.frame.w / 16), h: Int(r.frame.h / 16))
      frames[r.key] = f
      for id in r.settled { region[id] = r.key }
      for y in f.y..<(f.y + f.h) {
        for x in f.x..<(f.x + f.w) where x >= 0 && y >= 0 && x < cols && y < rows { cost[y * cols + x] = 30 }
      }
    }
    for y in 0..<rows {
      for x in 0..<cols where x < 2 || y < 2 || x >= cols - 2 || y >= rows - 2 { cost[y * cols + x] = -1 }
    }
    // One trunk per pair of regions, in a fixed order.
    var pairs: [String: (a: String, b: String, ahead: Bool)] = [:]
    var crossing: [(road: AtlasRoad, from: String, to: String)] = []
    for road in map.drawnRoads {
      guard let ra = region[road.from], let rb = region[road.to], ra != rb else { continue }
      crossing.append((road, ra, rb))
      let key = ra < rb ? ra + "|" + rb : rb + "|" + ra
      let old = pairs[key]
      pairs[key] = (ra < rb ? ra : rb, ra < rb ? rb : ra, (old?.ahead ?? false) || road.ahead)
    }
    var gateIndex: [String: Int] = [:]
    func gate(_ from: String, toward: String) -> (Int, Int) {
      let a = frames[from]!, b = frames[toward]!
      let dx = (2 * b.x + b.w) - (2 * a.x + a.w), dy = (2 * b.y + b.h) - (2 * a.y + a.h)
      if abs(dx) >= abs(dy) {
        return (dx > 0 ? a.x + a.w : a.x - 1, a.y + a.h / 2)
      }
      return (a.x + a.w / 2, dy > 0 ? a.y + a.h : a.y - 1)
    }
    for key in pairs.keys.sorted() {
      let pair = pairs[key]!
      let ga = gate(pair.a, toward: pair.b), gb = gate(pair.b, toward: pair.a)
      for (r, g, other) in [(pair.a, ga, pair.b), (pair.b, gb, pair.a)] {
        let id = r + "|\(g.0)|\(g.1)"
        if let i = gateIndex[id] {
          gates[i].targets.append(other)
        } else {
          gateIndex[id] = gates.count
          gates.append(AtlasGate(region: r, x: g.0 * 4 + 2, y: g.1 * 4 + 2, targets: [other]))
        }
      }
      let path = Self.search(from: ga.1 * cols + ga.0, to: gb.1 * cols + gb.0, cost: cost, cols: cols)
      for c in path where cost[c] > 1 { cost[c] = 1 }
      trunks.append(AtlasTrunk(a: pair.a, b: pair.b, cells: path, ahead: pair.ahead))
    }
    // Stubs: from each book with a road to another region, towards that region's gate.
    for c in crossing {
      for (id, here, there, ahead) in [(c.road.from, c.from, c.to, c.road.ahead), (c.road.to, c.to, c.from, c.road.ahead)] {
        let g = gate(here, toward: there), b = map.books[id]!
        let bx = AtlasPixels.d(b.x), by = AtlasPixels.d(b.y) + 3
        let gx = g.0 * 4 + 2, gy = g.1 * 4 + 2
        let dx = abs(gx - bx) >= abs(gy - by) ? (gx > bx ? 1 : -1) : 0
        let dy = dx == 0 ? (gy > by ? 1 : -1) : 0
        if let i = stubs.firstIndex(where: { $0.x == bx && $0.y == by && $0.dx == dx && $0.dy == dy }) {
          stubs[i].ahead = stubs[i].ahead || ahead
        } else {
          stubs.append(AtlasStub(x: bx, y: by, dx: dx, dy: dy, ahead: ahead))
        }
      }
    }
  }

  // A* over 4-neighbour cells; ties break on the cell index so every platform finds the same path.
  static func search(from start: Int, to goal: Int, cost: [Int], cols: Int) -> [Int] {
    let n = cost.count
    guard start >= 0, goal >= 0, start < n, goal < n, cost[start] >= 0, cost[goal] >= 0 else { return [] }
    func h(_ i: Int) -> Int { abs(i % cols - goal % cols) + abs(i / cols - goal / cols) }
    var g = [Int](repeating: Int.max, count: n), parent = [Int](repeating: -1, count: n)
    var heap: [(f: Int, i: Int)] = []
    func less(_ a: (f: Int, i: Int), _ b: (f: Int, i: Int)) -> Bool { a.f < b.f || (a.f == b.f && a.i < b.i) }
    func push(_ e: (f: Int, i: Int)) {
      heap.append(e)
      var k = heap.count - 1
      while k > 0 {
        let up = (k - 1) / 2
        if !less(heap[k], heap[up]) { break }
        heap.swapAt(k, up)
        k = up
      }
    }
    func pop() -> (f: Int, i: Int) {
      let top = heap[0]
      let last = heap.removeLast()
      if !heap.isEmpty {
        heap[0] = last
        var k = 0
        while true {
          let l = 2 * k + 1, r = l + 1
          var m = k
          if l < heap.count && less(heap[l], heap[m]) { m = l }
          if r < heap.count && less(heap[r], heap[m]) { m = r }
          if m == k { break }
          heap.swapAt(k, m)
          k = m
        }
      }
      return top
    }
    g[start] = 0
    push((h(start), start))
    while !heap.isEmpty {
      let e = pop()
      if e.i == goal { break }
      if e.f != g[e.i] + h(e.i) { continue }
      let x = e.i % cols
      for nb in [x + 1 < cols ? e.i + 1 : -1, x > 0 ? e.i - 1 : -1, e.i + cols < n ? e.i + cols : -1, e.i - cols] {
        guard nb >= 0, cost[nb] >= 0 else { continue }
        let ng = g[e.i] + cost[nb]
        if ng < g[nb] {
          g[nb] = ng
          parent[nb] = e.i
          push((ng + h(nb), nb))
        }
      }
    }
    guard g[goal] != Int.max else { return [] }
    var path = [goal]
    while path.last! != start { path.append(parent[path.last!]) }
    return path.reversed()
  }
}
