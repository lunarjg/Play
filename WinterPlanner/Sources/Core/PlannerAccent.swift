import Foundation

// A single six-digit RGB preference, independent of category and event colours.
struct PlannerAccent: Equatable {
  static let original = "21614D"
  static let key = "plannerAccentRGB"
  let hex: String

  init(_ value: String?) {
    if let value, value.utf8.count == 6, value.utf8.allSatisfy({
      (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
    }) {
      hex = value.uppercased()
    } else { hex = Self.original }
  }

  struct RGB {
    let red: Double, green: Double, blue: Double
    init(_ hex: String) {
      let n = Int(hex, radix: 16) ?? 0
      red = Double(n >> 16) / 255
      green = Double((n >> 8) & 255) / 255
      blue = Double(n & 255) / 255
    }
    init(_ r: Double, _ g: Double, _ b: Double) { red = r; green = g; blue = b }
    var luminance: Double {
      func linear(_ x: Double) -> Double {
        x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
  }

  func color(dark: Bool) -> RGB {
    if hex == Self.original && dark { return RGB("8ACCAD") }
    let base = RGB(hex)
    // Mix only as far as necessary for legible text on the planner background.
    func readable(_ rgb: RGB) -> Bool { dark ? rgb.luminance >= 0.40 : rgb.luminance <= 0.135 }
    if readable(base) { return base }
    func mix(_ t: Double) -> RGB {
      let offset = dark ? t : 0
      return RGB(base.red * (1 - t) + offset, base.green * (1 - t) + offset,
        base.blue * (1 - t) + offset)
    }
    var low = 0.0, high = 1.0
    for _ in 0..<10 {
      let mid = (low + high) / 2
      if readable(mix(mid)) { high = mid } else { low = mid }
    }
    return mix(high)
  }

  static func read(_ url: URL?) -> Self {
    guard let url, let file = try? FileHandle(forReadingFrom: url) else { return Self(nil) }
    defer { try? file.close() }
    guard let bytes = try? file.read(upToCount: 7) else { return Self(nil) }
    return Self(String(data: bytes, encoding: .ascii))
  }

  #if os(macOS)
  static var file: URL? {
    WidgetAgenda.file?.deletingLastPathComponent().appendingPathComponent("widget-accent.txt")
  }
  #endif
}
