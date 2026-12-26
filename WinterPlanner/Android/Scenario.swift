import Foundation

// Disposable integration test backend for the APK page.
@main
struct Scenario {
  static func main() throws {
    let file = URL(fileURLWithPath: CommandLine.arguments[1])
    var a: Archive
    if FileManager.default.fileExists(atPath: file.path) {
      a = try Files.decode(Data(contentsOf: file))
    } else {
      a = Archive()
      a.phone = PhoneHistory()
      var item = Entry()
      item.title = "이동 연습"
      item.start = Dates.day(2027, 1, 5)
      item.end = item.start
      a.entries = [item]
      var goal = Goal()
      goal.title = "집중하기"
      a.goals = [goal]
    }
    let data = FileHandle.standardInput.readDataToEndOfFile()
    if !data.isEmpty {
      let q = try JSONDecoder().decode(PhoneQueue.self, from: data)
      var restored = a
      try PhoneLink.merge(q, into: &a, catalog: nil)
      try PhoneLink.merge(q, into: &a, catalog: nil)
      try PhoneLink.reconcile(a, into: &restored)
      precondition(restored.entries == a.entries)
      let next = (a.phone?.revision ?? 0) + 1
      a.phone?.revision = next
    }
    try Files.encode(a).write(to: file)
    FileHandle.standardOutput.write(try PhoneLink.snapshot(a, now: Dates.day(2027, 1, 5)))
  }
}
