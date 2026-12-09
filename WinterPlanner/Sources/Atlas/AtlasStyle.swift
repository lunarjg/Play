import SwiftUI

// Medieval map look for the Atlas page. The frame (parchment, sea, compass, cartouche) is
// medieval everywhere; each region's tint, border ornament, label and settlement icon follow
// the era its field was born in. Status marks (banner, marker, fading) and the road ahead look
// the same in every era. Mobile/Index.html draws the same styles in SVG.
struct AtlasPalette {
  let paper: Color, paperDeep: Color, ink: Color, faint: Color, sea: Color
  let ahead: Color, banner: Color, marker: Color
  // Night parchment in dark mode keeps the map look without a glaring sheet of paper.
  static func of(_ scheme: ColorScheme) -> AtlasPalette {
    scheme == .dark
      ? AtlasPalette(
        paper: Color(hex: "2B241B"), paperDeep: Color(hex: "1F1A13"), ink: Color(hex: "EADBBC"),
        faint: Color(hex: "B9A886"), sea: Color(hex: "1C2826"), ahead: Color(hex: "F0B44C"),
        banner: Color(hex: "E0674F"), marker: Color(hex: "F0B44C"))
      : AtlasPalette(
        paper: Color(hex: "F1E4C5"), paperDeep: Color(hex: "DCC69A"), ink: Color(hex: "3B2A17"),
        faint: Color(hex: "6E5838"), sea: Color(hex: "C8D3C6"), ahead: Color(hex: "B5361F"),
        banner: Color(hex: "A8321F"), marker: Color(hex: "B07A12"))
  }
}

enum AtlasEra {
  static func tint(_ era: String?) -> Color {
    switch era {
    case "ancient": return Color(hex: "C2693B")
    case "early-modern": return Color(hex: "9A7A3A")
    case "c19": return Color(hex: "5B6E80")
    case "belle-epoque": return Color(hex: "6F9460")
    case "mid-c20": return Color(hex: "B6503A")
    default: return Color(hex: "8C7A5A")
    }
  }
  static func label(_ era: String?, size: Double) -> Font {
    switch era {
    case "ancient": return .system(size: size, weight: .semibold, design: .serif)
    case "early-modern": return .system(size: size, weight: .regular, design: .serif).italic()
    case "c19": return .system(size: size, weight: .bold, design: .serif).smallCaps()
    case "belle-epoque": return .system(size: size, weight: .light, design: .serif).italic()
    case "mid-c20": return .system(size: size, weight: .bold, design: .default)
    default: return .system(size: size, weight: .semibold, design: .serif).smallCaps()
    }
  }
  // Ancient labels are carved in capitals; others keep their case.
  static func text(_ era: String?, _ s: String) -> String { era == "ancient" ? s.uppercased() : s }

  // Era ornament along a region's border.
  static func border(_ era: String?, _ r: CGRect) -> Path {
    var p = Path()
    switch era {
    case "ancient":
      // Meander (Greek key) bands along top and bottom.
      p.addRect(r.insetBy(dx: 3, dy: 3))
      let step = 14.0
      for y in [r.minY + 7, r.maxY - 19] {
        var x = r.minX + 10
        while x + step <= r.maxX - 10 {
          p.move(to: CGPoint(x: x, y: y + 12))
          p.addLine(to: CGPoint(x: x, y: y))
          p.addLine(to: CGPoint(x: x + 10, y: y))
          p.addLine(to: CGPoint(x: x + 10, y: y + 8))
          p.addLine(to: CGPoint(x: x + 4, y: y + 8))
          p.addLine(to: CGPoint(x: x + 4, y: y + 4))
          x += step
        }
      }
    case "early-modern":
      // Copperplate frame with hatching and acanthus curls at the corners.
      p.addRect(r.insetBy(dx: 2, dy: 2))
      p.addRect(r.insetBy(dx: 6, dy: 6))
      var x = r.minX + 8
      while x < r.maxX - 8 {
        p.move(to: CGPoint(x: x, y: r.minY + 6))
        p.addLine(to: CGPoint(x: x + 4, y: r.minY + 2))
        p.move(to: CGPoint(x: x, y: r.maxY - 2))
        p.addLine(to: CGPoint(x: x + 4, y: r.maxY - 6))
        x += 6
      }
      for (cx, cy, sx, sy) in [
        (r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0), (r.minX, r.maxY, 1.0, -1.0),
        (r.maxX, r.maxY, -1.0, -1.0),
      ] {
        p.move(to: CGPoint(x: cx + sx * 6, y: cy + sy * 22))
        p.addCurve(
          to: CGPoint(x: cx + sx * 22, y: cy + sy * 6), control1: CGPoint(x: cx + sx * 6, y: cy + sy * 8),
          control2: CGPoint(x: cx + sx * 14, y: cy + sy * 16))
        p.addEllipse(in: CGRect(x: cx + sx * 12 - 3, y: cy + sy * 12 - 3, width: 6, height: 6))
      }
    case "c19":
      // Fine steel-engraved double rule with Gothic arches along the top.
      p.addRect(r.insetBy(dx: 2, dy: 2))
      p.addRect(r.insetBy(dx: 4.5, dy: 4.5))
      var x = r.minX + 10
      while x + 12 <= r.maxX - 10 {
        p.move(to: CGPoint(x: x, y: r.minY + 16))
        p.addQuadCurve(to: CGPoint(x: x + 6, y: r.minY + 7), control: CGPoint(x: x, y: r.minY + 9))
        p.addQuadCurve(to: CGPoint(x: x + 12, y: r.minY + 16), control: CGPoint(x: x + 12, y: r.minY + 9))
        x += 12
      }
    case "belle-epoque":
      // Art Nouveau: soft rounded frame with whiplash vines and leaves at two corners.
      p.addRoundedRect(in: r.insetBy(dx: 3, dy: 3), cornerSize: CGSize(width: 22, height: 22))
      p.move(to: CGPoint(x: r.minX + 8, y: r.maxY - 30))
      p.addCurve(
        to: CGPoint(x: r.minX + 60, y: r.maxY - 8), control1: CGPoint(x: r.minX + 6, y: r.maxY - 2),
        control2: CGPoint(x: r.minX + 40, y: r.maxY - 22))
      p.move(to: CGPoint(x: r.maxX - 8, y: r.minY + 30))
      p.addCurve(
        to: CGPoint(x: r.maxX - 60, y: r.minY + 8), control1: CGPoint(x: r.maxX - 6, y: r.minY + 2),
        control2: CGPoint(x: r.maxX - 40, y: r.minY + 22))
      for c in [CGPoint(x: r.minX + 34, y: r.maxY - 13), CGPoint(x: r.maxX - 34, y: r.minY + 13)] {
        p.move(to: CGPoint(x: c.x - 6, y: c.y))
        p.addQuadCurve(to: CGPoint(x: c.x + 6, y: c.y), control: CGPoint(x: c.x, y: c.y - 7))
        p.addQuadCurve(to: CGPoint(x: c.x - 6, y: c.y), control: CGPoint(x: c.x, y: c.y + 7))
      }
    case "mid-c20":
      // Modernist: one firm rule and geometric primitives at the corners.
      p.addRect(r.insetBy(dx: 2, dy: 2))
      p.addEllipse(in: CGRect(x: r.minX + 8, y: r.minY + 8, width: 10, height: 10))
      p.addRect(CGRect(x: r.maxX - 18, y: r.minY + 8, width: 10, height: 10))
      p.move(to: CGPoint(x: r.minX + 8, y: r.maxY - 8))
      p.addLine(to: CGPoint(x: r.minX + 18, y: r.maxY - 8))
      p.addLine(to: CGPoint(x: r.minX + 13, y: r.maxY - 17))
      p.closeSubpath()
    default:
      // Plain medieval double ink border.
      p.addRect(r.insetBy(dx: 2, dy: 2))
      p.addRect(r.insetBy(dx: 5, dy: 5))
    }
    return p
  }
  static func borderWidth(_ era: String?) -> Double {
    switch era {
    case "c19": return 0.7
    case "mid-c20": return 2.2
    case "belle-epoque": return 1.3
    default: return 1.1
    }
  }
}

// Settlement icon by era (temple, observatory, university, lecture hall, institute, keep).
struct SettlementIcon: Shape {
  let era: String?
  let ruin: Bool
  func path(in r: CGRect) -> Path {
    var p = Path()
    let w = r.width, h = r.height, x = r.minX, y = r.minY
    if ruin {
      p.move(to: CGPoint(x: x + w * 0.1, y: y + h))
      p.addLine(to: CGPoint(x: x + w * 0.1, y: y + h * 0.45))
      p.addLine(to: CGPoint(x: x + w * 0.3, y: y + h * 0.6))
      p.move(to: CGPoint(x: x + w * 0.55, y: y + h))
      p.addLine(to: CGPoint(x: x + w * 0.55, y: y + h * 0.3))
      p.addLine(to: CGPoint(x: x + w * 0.75, y: y + h * 0.5))
      p.move(to: CGPoint(x: x, y: y + h))
      p.addLine(to: CGPoint(x: x + w, y: y + h))
      return p
    }
    switch era {
    case "ancient":
      p.move(to: CGPoint(x: x, y: y + h * 0.35))
      p.addLine(to: CGPoint(x: x + w / 2, y: y))
      p.addLine(to: CGPoint(x: x + w, y: y + h * 0.35))
      p.closeSubpath()
      for i in 0..<4 {
        let cx = x + w * (0.15 + 0.233 * Double(i))
        p.addRect(CGRect(x: cx - w * 0.05, y: y + h * 0.4, width: w * 0.1, height: h * 0.5))
      }
      p.addRect(CGRect(x: x, y: y + h * 0.9, width: w, height: h * 0.1))
    case "early-modern":
      p.addRect(CGRect(x: x + w * 0.15, y: y + h * 0.5, width: w * 0.7, height: h * 0.5))
      p.addArc(
        center: CGPoint(x: x + w / 2, y: y + h * 0.5), radius: w * 0.35, startAngle: .degrees(180),
        endAngle: .degrees(360), clockwise: false)
      p.closeSubpath()
      p.move(to: CGPoint(x: x + w * 0.5, y: y + h * 0.3))
      p.addLine(to: CGPoint(x: x + w * 0.85, y: y + h * 0.05))
    case "c19":
      p.addRect(CGRect(x: x + w * 0.1, y: y + h * 0.45, width: w * 0.8, height: h * 0.55))
      p.move(to: CGPoint(x: x + w * 0.38, y: y + h * 0.45))
      p.addLine(to: CGPoint(x: x + w * 0.38, y: y + h * 0.15))
      p.addLine(to: CGPoint(x: x + w * 0.5, y: y))
      p.addLine(to: CGPoint(x: x + w * 0.62, y: y + h * 0.15))
      p.addLine(to: CGPoint(x: x + w * 0.62, y: y + h * 0.45))
      p.move(to: CGPoint(x: x + w * 0.42, y: y + h))
      p.addQuadCurve(to: CGPoint(x: x + w * 0.58, y: y + h), control: CGPoint(x: x + w * 0.5, y: y + h * 0.55))
    case "belle-epoque":
      p.addRect(CGRect(x: x + w * 0.05, y: y + h * 0.5, width: w * 0.9, height: h * 0.5))
      p.move(to: CGPoint(x: x + w * 0.05, y: y + h * 0.5))
      p.addQuadCurve(to: CGPoint(x: x + w * 0.95, y: y + h * 0.5), control: CGPoint(x: x + w * 0.5, y: y - h * 0.15))
      p.addEllipse(in: CGRect(x: x + w * 0.4, y: y + h * 0.62, width: w * 0.2, height: h * 0.2))
    case "mid-c20":
      p.addRect(CGRect(x: x, y: y + h * 0.25, width: w, height: h * 0.75))
      for i in 0..<3 {
        for j in 0..<2 {
          p.addRect(
            CGRect(x: x + w * (0.12 + 0.3 * Double(i)), y: y + h * (0.38 + 0.3 * Double(j)), width: w * 0.16, height: h * 0.16))
        }
      }
    default:
      // Medieval keep with crenellations.
      p.move(to: CGPoint(x: x + w * 0.15, y: y + h))
      p.addLine(to: CGPoint(x: x + w * 0.15, y: y + h * 0.2))
      for i in 0..<3 {
        let bx = x + w * (0.15 + 0.233 * Double(i))
        p.addLine(to: CGPoint(x: bx + w * 0.117, y: y + h * 0.2))
        p.addLine(to: CGPoint(x: bx + w * 0.117, y: y + h * 0.32))
        p.addLine(to: CGPoint(x: bx + w * 0.233, y: y + h * 0.32))
        p.addLine(to: CGPoint(x: bx + w * 0.233, y: y + h * 0.2))
      }
      p.addLine(to: CGPoint(x: x + w * 0.85, y: y + h))
      p.closeSubpath()
    }
    return p
  }
}

// Cleared banner on a pole.
struct Banner: Shape {
  func path(in r: CGRect) -> Path {
    var p = Path()
    p.move(to: CGPoint(x: r.minX, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.2))
    p.addLine(to: CGPoint(x: r.minX + r.width * 0.4, y: r.minY + r.height * 0.4))
    p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.6))
    p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.7))
    p.closeSubpath()
    return p
  }
}
