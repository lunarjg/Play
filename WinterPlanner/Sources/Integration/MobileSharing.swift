import SwiftUI

private enum SharedFiles {
  static func coordinated<T>(_ url: URL, writing: Bool = false, _ action: @escaping (URL) throws -> T) throws -> T {
    let cloud = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/CloudStorage").path + "/"
    let managed = url.resolvingSymlinksInPath().path.hasPrefix(cloud)
      || (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true
    if !managed { return try action(url) }
    var failure: NSError?
    var result: Result<T, Error>?
    let access: (URL) -> Void = { target in result = Result { try action(target) } }
    let coordinator = NSFileCoordinator()
    if writing {
      coordinator.coordinate(writingItemAt: url, options: [], error: &failure, byAccessor: access)
    } else {
      coordinator.coordinate(readingItemAt: url, options: [], error: &failure, byAccessor: access)
    }
    if let failure { throw failure }
    guard let result else { throw PlannerError("Shared folder is unavailable.") }
    return try result.get()
  }

  static func inbox(_ folder: URL, pair: UUID) throws -> PhoneQueue? {
    let inbox = folder.appendingPathComponent(PhoneLink.queueName)
    return try coordinated(inbox) { url in
      let bytes = try Files.read(url)
      if try placeholder(bytes) { return nil }
      let q = try JSONDecoder().decode(PhoneQueue.self, from: bytes)
      guard q.kind == "phone-edits", q.format == 1, q.pair == pair, q.operations.count <= 1000 else {
        throw PlannerError("The Android changes file belongs to a different planner or version.")
      }
      return q
    }
  }
  static func placeholder(_ data: Data) throws -> Bool {
    (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["kind"] as? String == "empty"
  }
  static func put(_ bytes: Data, folder: URL, pair: UUID) throws {
    try coordinated(folder.appendingPathComponent(PhoneLink.snapshotName), writing: true) { url in
      let old = try Files.read(url)
      if !(try placeholder(old)) {
        let obj = try JSONSerialization.jsonObject(with: old) as? [String: Any]
        guard obj?["kind"] as? String == "mobile-snapshot", obj?["pair"] as? String == pair.uuidString else {
          throw PlannerError("The shared folder contains another planner. Select its matching backup or a new folder.")
        }
      }
      guard old != bytes else { return }
      // Keep the cloud provider's existing document ID.
      let f = try FileHandle(forWritingTo: url)
      defer { try? f.close() }
      try f.seek(toOffset: 0)
      try f.write(contentsOf: bytes)
      try f.truncate(atOffset: UInt64(bytes.count))
      try f.synchronize()
    }
  }
}

@MainActor final class MobileSharing: ObservableObject {
  @Published var status = "Disconnected"
  @Published var folder: URL?
  @Published var busy = false
  private var timer: Timer?
  private var previous: Archive?
  private var previousDay: Date?
  weak var store: Store?
  func start(_ store: Store, resume: Bool) {
    self.store = store
    if resume, let path = UserDefaults.standard.string(forKey: "mobileFolder") {
      connect(URL(fileURLWithPath: path))
    }
  }
  func connect(_ url: URL) {
    guard ensurePair() else { return }
    disconnect()
    folder = url
    UserDefaults.standard.set(url.path, forKey: "mobileFolder")
    timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.refresh() }
    }
    refresh()
  }
  func disconnect() {
    timer?.invalidate(); timer = nil
    folder = nil; previous = nil
    UserDefaults.standard.removeObject(forKey: "mobileFolder")
    status = "Disconnected"
  }
  func ensurePair() -> Bool {
    guard let store, !store.blocked else { status = "Restore your local backup first."; return false }
    return store.data.phone != nil || store.change { $0.phone = PhoneHistory() }
  }
  func refresh(force: Bool = false) {
    guard !busy, let folder, let store, !store.blocked, let pair = store.data.phone?.pair else { return }
    busy = true
    Task {
      defer { busy = false }
      do {
        let queue = try await Task.detached { try SharedFiles.inbox(folder, pair: pair) }.value
        guard self.folder == folder, store.data.phone?.pair == pair else { return }
        if let queue, queue.operations.contains(where: { store.data.phone?.receipts[$0.id.uuidString] == nil }) {
          guard store.change({ try PhoneLink.merge(queue, into: &$0) }) else {
            throw PlannerError(store.message ?? "Could not save Android changes.")
          }
        }
        let day = Dates.local.startOfDay(for: Date())
        let archive = store.data
        if force || previous != archive || previousDay != day {
          try await Task.detached {
            try SharedFiles.put(PhoneLink.snapshot(archive), folder: folder, pair: pair)
          }.value
          guard self.folder == folder else { return }
          previous = archive; previousDay = day
        }
        status = "Last checked " + Date().formatted(date: .omitted, time: .standard)
      } catch {
        if self.folder == folder { status = error.localizedDescription }
      }
    }
  }
}

struct MobileSettings: View {
  @EnvironmentObject var service: MobileSharing
  @EnvironmentObject var store: Store
  @LocalState private var note = ""
  var body: some View {
    Section("Android companion") {
      Text("Connect the private “Winter Planner Sync” folder created by your Google script, or exchange files directly.").font(.callout)
      if let folder = service.folder {
        Text(folder.lastPathComponent)
        HStack {
          Button("Sync now") { service.refresh(force: true) }.disabled(service.busy)
          Button("Disconnect") { service.disconnect() }.disabled(service.busy)
        }
      } else {
        Button("Connect Google Drive folder…") {
          let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false
          if p.runModal() == .OK, let u = p.url {
            guard [PhoneLink.snapshotName, PhoneLink.queueName].allSatisfy({ FileManager.default.fileExists(atPath: u.appendingPathComponent($0).path) })
            else { note = "Select the folder containing both JSON files created by the script."; return }
            note = ""; service.connect(u)
          }
        }
      }
      Text(service.status).font(.caption)
      Button("Export mobile snapshot…") {
        let p = NSSavePanel(); p.nameFieldStringValue = PhoneLink.snapshotName
        guard p.runModal() == .OK, let u = p.url, service.ensurePair() else { return }
        do { try PhoneLink.snapshot(store.data).write(to: u, options: .atomic); note = "Snapshot exported." }
        catch { note = error.localizedDescription }
      }
      Button("Import Android changes…") {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
          let q = try JSONDecoder().decode(PhoneQueue.self, from: Files.read(u))
          if store.change({ try PhoneLink.merge(q, into: &$0) }) {
            let conflicts = q.operations.filter { !(store.data.phone?.receipts[$0.id.uuidString] ?? "").isEmpty }.count
            note = "Processed changes · " + String(conflicts) + " needing review. Export a fresh snapshot to acknowledge."
          } else { note = store.message ?? "Import failed." }
        } catch { note = error.localizedDescription }
      }
      if !note.isEmpty { Text(note).font(.caption) }
    }
  }
}
