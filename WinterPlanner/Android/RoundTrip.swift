import Foundation

// Read the exact queue produced by the APK test, then return the Mac's snapshot.
@main
struct RoundTrip {
  static func main() throws {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    let queue = try JSONDecoder().decode(PhoneQueue.self, from: data)
    var archive = Archive()
    let previous = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    archive.phone = try JSONDecoder().decode(PhoneHistory.self, from: previous)
    let previousCount = archive.phone!.receipts.count
    try PhoneLink.merge(queue, into: &archive, catalog: nil)
    try PhoneLink.merge(queue, into: &archive, catalog: nil)
    precondition(archive.entries.count == 1)
    let item = archive.entries[0]
    precondition(item.title == "기하학 공부" && item.status == .completed)
    precondition(archive.phone?.receipts.count == previousCount + 2)
    archive.phone?.revision = 10000
    FileHandle.standardOutput.write(try PhoneLink.snapshot(archive, now: Dates.day(2027, 1, 5)))
  }
}
