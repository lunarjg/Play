import Foundation

// Field unlocks and quests: soft locks that turn the Atlas into a game. A locked field is still
// open for study; the lock only recommends what to learn first. Computed from AtlasSummary so the
// XP attribution is the same as on the map (each book counts for its primary field).
enum AtlasFieldState: String {
  case open, unlocked, locked
}

struct AtlasAtomProgress: Equatable {
  let atom: UnlockAtom
  let have: Int, need: Int
  let met: Bool
  let label: String  // Korean, e.g. "선형대수 200 XP"
  // Share still missing, 0 (met) ... 1 (nothing yet).
  var remaining: Double { met ? 0 : need <= 0 ? 1 : max(0, min(1, 1 - Double(have) / Double(need))) }
  var text: String { label + " (\(min(have, need))/\(need))" }
}

struct AtlasRequirementProgress: Equatable {
  let groups: [[AtlasAtomProgress]]
  var met: Bool { groups.allSatisfy { $0.contains(where: \.met) } }
  // Average over the AND-groups of the closest alternative's missing share.
  var remaining: Double {
    groups.isEmpty ? 0 : groups.map { g in g.map(\.remaining).min() ?? 1 }.reduce(0, +) / Double(groups.count)
  }
  // "선형대수 200 XP (120/200) · 군론 100 XP 또는 환론 100 XP (0/100)" — unmet groups only.
  var text: String {
    groups.filter { !$0.contains(where: \.met) }.map { g in g.map(\.text).joined(separator: " 또는 ") }
      .joined(separator: " · ")
  }
}

struct AtlasFieldProgress: Equatable {
  let key: String
  let state: AtlasFieldState
  let requirement: AtlasRequirementProgress
  let why: String
}

struct AtlasQuestProgress: Equatable, Identifiable {
  let id: String, name: String, title: String, why: String
  let requirement: AtlasRequirementProgress
  var done: Bool { requirement.met }
}

struct AtlasChallenge: Equatable {
  enum Reason: String { case closest, unlocked, open }
  let field: String
  let reason: Reason
  let starter: String?
}

struct AtlasAnnouncement: Equatable {
  let id: String  // "field:<key>" or "quest:<id>"
  let text: String  // "새 지역 개방: 대수적 위상수학!"
}

struct AtlasProgress {
  var fields: [String: AtlasFieldProgress] = [:]
  var quests: [AtlasQuestProgress] = []
  var challenges: [AtlasChallenge] = []

  init(_ map: AtlasSummary, catalog: Catalog) {
    let names = Dictionary(catalog.categories.map { ($0.key, $0.ko) }, uniquingKeysWith: { a, _ in a })
    let xp = Dictionary(map.regions.map { ($0.key, $0.xp) }, uniquingKeysWith: { a, _ in a })
    let visited = map.regions.filter { $0.xp > 0 }.count
    let best = map.regions.map(\.xp).max() ?? 0
    let total = map.regions.reduce(0) { $0 + $1.xp }
    func evaluate(_ atom: UnlockAtom) -> AtlasAtomProgress {
      switch atom.kind {
      case .field(let key, let need):
        guard let name = names[key] else {
          return AtlasAtomProgress(atom: atom, have: 0, need: max(1, need), met: false, label: "알 수 없는 분야 \(need) XP")
        }
        let have = xp[key] ?? 0
        return AtlasAtomProgress(atom: atom, have: have, need: need, met: have >= need, label: "\(name) \(need) XP")
      case .book(let id):
        guard let b = map.books[id], b.inCatalog else {
          return AtlasAtomProgress(atom: atom, have: 0, need: 1, met: false, label: "알 수 없는 책 완주")
        }
        let need = max(1, b.chapters)
        return AtlasAtomProgress(
          atom: atom, have: b.status == .cleared ? need : min(b.done, need), need: need,
          met: b.status == .cleared, label: "『\(b.title)』 완주")
      case .regions(let need):
        return AtlasAtomProgress(atom: atom, have: visited, need: need, met: visited >= need, label: "\(need)개 분야에서 XP")
      case .any(let need):
        return AtlasAtomProgress(atom: atom, have: best, need: need, met: best >= need, label: "한 분야에서 \(need) XP")
      case .total(let need):
        return AtlasAtomProgress(atom: atom, have: total, need: need, met: total >= need, label: "총 \(need) XP")
      case .unknown:
        return AtlasAtomProgress(atom: atom, have: 0, need: 1, met: false, label: "알 수 없는 조건")
      }
    }
    func requirement(_ r: UnlockRequirement) -> AtlasRequirementProgress {
      AtlasRequirementProgress(groups: r.groups.map { $0.map(evaluate) })
    }
    // Fields: the first unlock entry for each known field counts; fields without one are open.
    var rules: [String: CatalogUnlock] = [:]
    for u in catalog.unlocks ?? [] where names[u.field] != nil && rules[u.field] == nil { rules[u.field] = u }
    for r in map.regions {
      let rule = rules[r.key]
      let req = requirement(rule?.requires ?? UnlockRequirement([]))
      let state: AtlasFieldState = req.groups.isEmpty ? .open : req.met ? .unlocked : .locked
      fields[r.key] = AtlasFieldProgress(key: r.key, state: state, requirement: req, why: rule?.why ?? "")
    }
    var seen: Set<String> = []
    for q in catalog.quests ?? [] where !q.id.isEmpty && seen.insert(q.id).inserted {
      quests.append(
        AtlasQuestProgress(
          id: q.id, name: q.name, title: q.title ?? "", why: q.why ?? "", requirement: requirement(q.requires)))
    }
    // Next challenges: the locked field closest to opening, then unlocked and open fields not yet
    // visited (no book cleared or in progress), each with a starter book.
    let order = map.regions.map(\.key)
    if let closest = order.filter({ fields[$0]?.state == .locked })
      .min(by: { (fields[$0]!.requirement.remaining, $0) < (fields[$1]!.requirement.remaining, $1) })
    {
      challenges.append(AtlasChallenge(field: closest, reason: .closest, starter: Self.starter(closest, map)))
    }
    for reason in [AtlasChallenge.Reason.unlocked, .open] {
      for key in order where fields[key]?.state.rawValue == reason.rawValue {
        let r = map.region(key)!
        guard r.cleared == 0 && r.inProgress == 0 else { continue }
        challenges.append(AtlasChallenge(field: key, reason: reason, starter: Self.starter(key, map)))
      }
    }
  }

  // A book to begin a field with: unexplored and scored, with no prerequisite road from an uncleared
  // book outside the field; the lightest such book, else the lightest unexplored one.
  static func starter(_ key: String, _ map: AtlasSummary) -> String? {
    guard let r = map.region(key) else { return nil }
    let members = Set(r.members)
    let open = r.members.filter { map.books[$0]!.status == .unexplored && map.books[$0]!.scored }
    let blocked: (String) -> Bool = { id in
      map.roads.contains {
        $0.kind == "prereq" && $0.to == id && !members.contains($0.from) && map.books[$0.from]?.status != .cleared
      }
    }
    let light: (String, String) -> Bool = { (map.books[$0]!.totalXP, $0) < (map.books[$1]!.totalXP, $1) }
    return open.filter { !blocked($0) }.min(by: light) ?? open.min(by: light)
  }

  func state(_ field: String) -> AtlasFieldState { fields[field]?.state ?? .open }
  var titles: [String] { quests.filter { $0.done && !$0.title.isEmpty }.map(\.title) }

  // Everything that is achieved now, as announcement ids.
  func achieved(_ map: AtlasSummary, catalog: Catalog) -> [AtlasAnnouncement] {
    var out: [AtlasAnnouncement] = []
    for r in map.regions where fields[r.key]?.state == .unlocked {
      out.append(AtlasAnnouncement(id: "field:" + r.key, text: "새 지역 개방: \(r.ko)!"))
    }
    for q in quests where q.done {
      out.append(
        AtlasAnnouncement(
          id: "quest:" + q.id, text: "도전 과제 달성: \(q.name)" + (q.title.isEmpty ? "" : " — 칭호 '\(q.title)'")))
    }
    return out
  }

  // Compares what is achieved with what was already announced and records the new ones. An archive
  // without atlas memory (older data) marks everything current as seen and announces nothing.
  // Returns nil when nothing changed, so callers can skip saving.
  static func announce(_ a: inout Archive, catalog: Catalog) -> [AtlasAnnouncement]? {
    let map = AtlasSummary(a, catalog: catalog)
    let now = AtlasProgress(map, catalog: catalog).achieved(map, catalog: catalog)
    guard var memory = a.atlas else {
      a.atlas = AtlasMemory(announced: now.map(\.id), title: nil)
      return []
    }
    let seen = Set(memory.announced)
    let fresh = now.filter { !seen.contains($0.id) }
    guard !fresh.isEmpty else { return nil }
    memory.announced += fresh.map(\.id)
    a.atlas = memory
    return fresh
  }
}
