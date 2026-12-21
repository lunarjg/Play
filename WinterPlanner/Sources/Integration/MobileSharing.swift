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
  private struct Header: Decodable {
    let kind: String
    let format: Int
    let pair: UUID
    let revision: Int?
    let receipts: [String: String]
  }
  // Check before merging the inbox and again inside the coordinated write. A restored
  // backup may have a higher revision while missing previously acknowledged edits.
  @discardableResult private static func validate(_ old: Data, against local: PhoneHistory) throws -> Bool {
    if try placeholder(old) { return true }
    guard let header = try? JSONDecoder().decode(Header.self, from: old),
      header.kind == "mobile-snapshot", header.format == 1, header.pair == local.pair
    else { throw PlannerError("The shared folder contains another planner or an invalid snapshot.") }
    guard (0...(local.revision ?? 0)).contains(header.revision ?? 0),
      header.receipts.allSatisfy({ local.receipts[$0.key] == $0.value })
    else { throw PlannerError("Drive has a newer snapshot or different edit history. Check your Mac backup before syncing.") }
    return (header.revision ?? 0) < (local.revision ?? 0)
  }
  static func inspect(_ folder: URL, history: PhoneHistory) throws -> Bool {
    try coordinated(folder.appendingPathComponent(PhoneLink.snapshotName)) { url in
      let old = try Files.read(url)
      return try validate(old, against: history)
    }
  }
  static func put(_ bytes: Data, folder: URL, history: PhoneHistory) throws {
    try coordinated(folder.appendingPathComponent(PhoneLink.snapshotName), writing: true) { url in
      let old = try Files.read(url)
      try validate(old, against: history)
      guard old != bytes else { return }
      // Keep the cloud provider's existing document ID.
      let f = try FileHandle(forWritingTo: url)
      defer { try? f.close() }
      func replaceContents(_ data: Data) throws {
        try f.seek(toOffset: 0)
        try f.write(contentsOf: data)
        try f.truncate(atOffset: UInt64(data.count))
        try f.synchronize()
      }
      do { try replaceContents(bytes) }
      catch {
        do { try replaceContents(old) }
        catch { throw PlannerError("Drive write and recovery failed. Check the shared snapshot. Mac data is saved locally.") }
        throw error
      }
    }
  }
}

@MainActor final class MobileSharing: ObservableObject {
  @Published var status = "Disconnected"
  @Published var folder: URL?
  @Published var busy = false
  @Published private(set) var automatic = false
  private let defaults: UserDefaults
  init(defaults: UserDefaults = .standard) { self.defaults = defaults }
  private var timer: Timer?
  private var previous: Archive?
  private var previousDay: Date?
  weak var store: Store?
  func start(_ store: Store, resume: Bool) {
    self.store = store
    if resume, let path = defaults.string(forKey: "mobileFolder") {
      folder = URL(fileURLWithPath: path)
      status = "Connected · Manual sync"
      if defaults.bool(forKey: "mobileAutomatic") { setAutomatic(true) }
    }
  }
  func connect(_ url: URL) {
    guard !busy, ensurePair() else { return }
    disconnect()
    folder = url
    defaults.set(url.path, forKey: "mobileFolder")
    refresh()
  }
  func setAutomatic(_ enabled: Bool) {
    guard folder != nil else { return }
    timer?.invalidate(); timer = nil
    automatic = enabled
    defaults.set(enabled, forKey: "mobileAutomatic")
    guard enabled else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
      Task { @MainActor in if self?.automatic == true { self?.refresh() } }
    }
    refresh()
  }
  func disconnect() {
    timer?.invalidate(); timer = nil
    automatic = false
    defaults.removeObject(forKey: "mobileAutomatic")
    folder = nil; previous = nil
    defaults.removeObject(forKey: "mobileFolder")
    status = "Disconnected"
  }
  func exportSnapshot(to destination: URL) throws {
    if let folder {
      let path = destination.standardizedFileURL.resolvingSymlinksInPath().path
      for name in [PhoneLink.snapshotName, PhoneLink.queueName] {
        let managed = folder.appendingPathComponent(name).standardizedFileURL.resolvingSymlinksInPath().path
        if managed.caseInsensitiveCompare(path) == .orderedSame {
          throw PlannerError("Use Sync now for the connected files. Export to a separate location.")
        }
      }
    }
    guard let store, ensurePair() else { throw PlannerError("Restore your local backup first.") }
    try PhoneLink.snapshot(store.data).write(to: destination, options: .atomic)
  }
  func ensurePair() -> Bool {
    guard let store, !store.blocked else { status = "Restore your local backup first."; return false }
    return store.data.phone != nil || store.change { $0.phone = PhoneHistory() }
  }
  func refresh(force: Bool = false) {
    guard !busy, let folder, let store else { return }
    guard !store.blocked, let history = store.data.phone else {
      status = "Sync paused. Restore your backup or reconnect this planner."
      return
    }
    let pair = history.pair
    busy = true
    Task {
      defer { busy = false }
      do {
        let (needsPublish, queue) = try await Task.detached {
          let needsPublish = try SharedFiles.inspect(folder, history: history)
          return (needsPublish, try SharedFiles.inbox(folder, pair: pair))
        }.value
        guard self.folder == folder, store.data.phone?.pair == pair else { return }
        if let queue, queue.operations.contains(where: { store.data.phone?.receipts[$0.id.uuidString] == nil }) {
          guard store.change({ try PhoneLink.merge(queue, into: &$0) }) else {
            throw PlannerError(store.message ?? "Could not save Android changes.")
          }
        }
        let day = Dates.local.startOfDay(for: Date())
        let archive = store.data
        guard let latest = archive.phone else { return }
        if needsPublish || force || previous != archive || previousDay != day {
          try await Task.detached {
            try SharedFiles.put(PhoneLink.snapshot(archive), folder: folder, history: latest)
          }.value
          guard self.folder == folder else { return }
          previous = archive; previousDay = day
        }
        let rejected = queue?.operations.filter { !(latest.receipts[$0.id.uuidString] ?? "").isEmpty }.count ?? 0
        status = (rejected > 0 ? "Review \(rejected) edits on Android. " : "") + "Folder checked " + Date().formatted(date: .omitted, time: .standard)
      } catch {
        if self.folder == folder { status = error.localizedDescription }
      }
    }
  }
}

struct MobileSettings: View {
  let hostWindow: () -> NSWindow?
  @EnvironmentObject var service: MobileSharing
  @EnvironmentObject var store: Store
  @LocalState private var note = ""
  var body: some View {
    Section("Android companion") {
      Text("Connect the private Winter Planner Sync folder created by your Google script, or exchange files directly.").font(.callout)
      if let folder = service.folder {
        Text(folder.lastPathComponent)
        Toggle("Auto-sync every 30 seconds while open",
          isOn: Binding(get: { service.automatic }, set: { service.setAutomatic($0) }))
          .disabled(service.busy)
        Text("Checks the local folder. Drive transfers may take longer.").font(.caption)
        HStack {
          Button("Sync now") { service.refresh(force: true) }.disabled(service.busy)
          Button("Disconnect") { service.disconnect() }.disabled(service.busy)
        }
      } else {
        Button("Connect Google Drive folder…") {
          let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false
          guard let host = hostWindow() else { return }
          p.beginSheetModal(for: host) { response in
            guard response == .OK, let u = p.url else { return }
            guard [PhoneLink.snapshotName, PhoneLink.queueName].allSatisfy({ FileManager.default.fileExists(atPath: u.appendingPathComponent($0).path) })
            else { note = "Select the folder containing both JSON files created by the script."; return }
            note = ""; service.connect(u)
          }
        }
      }
      Text(service.status).font(.caption)
      Button("Export mobile snapshot…") {
        let p = NSSavePanel(); p.nameFieldStringValue = PhoneLink.snapshotName
        guard let host = hostWindow() else { return }
        p.beginSheetModal(for: host) { response in
          guard response == .OK, let u = p.url else { return }
          do { try service.exportSnapshot(to: u); note = "Snapshot exported." }
          catch { note = error.localizedDescription }
        }
      }
      Button("Import Android changes…") {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]
        guard let host = hostWindow() else { return }
        p.beginSheetModal(for: host) { response in
          guard response == .OK, let u = p.url else { return }
          do {
            let q = try JSONDecoder().decode(PhoneQueue.self, from: Files.read(u))
            if store.change({ try PhoneLink.merge(q, into: &$0) }) {
              let conflicts = q.operations.filter { !(store.data.phone?.receipts[$0.id.uuidString] ?? "").isEmpty }.count
              note = "Processed changes · " + String(conflicts) + " needing review. Export a fresh snapshot to acknowledge."
            } else { note = store.message ?? "Import failed." }
          } catch { note = error.localizedDescription }
        }
      }
      if !note.isEmpty { Text(note).font(.caption) }
    }
  }
}
