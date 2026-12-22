import AppKit
import Security
import SwiftUI

// The token stays out of preferences, the command line, the build environment and logs.
private enum UpdateAccess {
  private static var query: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: "io.github.lunarjg.WinterPlanner.Updates",
     kSecAttrAccount as String: "github.com/lunarjg/Play"]
  }
  static func read() throws -> Data {
    var lookup = query
    lookup[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(lookup as CFDictionary, &result)
    if status == errSecItemNotFound { return Data() } // Try an existing gh login.
    guard status == errSecSuccess, let data = result as? Data else {
      throw PlannerError("키체인에서 GitHub 토큰을 읽을 수 없습니다.")
    }
    return data
  }
  static func save(_ value: String) throws {
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.hasPrefix("github_pat_"), text.count <= 512,
          text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else {
      throw PlannerError("GitHub의 Fine-grained 토큰을 입력하세요.")
    }
    let changes: [String: Any] = [kSecValueData as String: Data(text.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
    var code = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
    if code == errSecItemNotFound {
      code = SecItemAdd(query.merging(changes) { _, value in value } as CFDictionary, nil)
    }
    guard code == errSecSuccess else { throw PlannerError("키체인에 저장하지 못했습니다.") }
  }
  static func remove() throws {
    let code = SecItemDelete(query as CFDictionary)
    guard code == errSecSuccess || code == errSecItemNotFound else {
      throw PlannerError("키체인 항목을 삭제할 수 없습니다.")
    }
  }
}

private enum UpdateTool {
  static func process(_ arguments: [String]) throws -> Process {
    guard let url = Bundle.main.url(forResource: "PlannerUpdate", withExtension: "py") else {
      throw PlannerError("업데이트 도우미가 없습니다. 앱을 다시 빌드하세요.")
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    process.arguments = ["-I", "-B", url.path] + arguments
    process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    return process
  }
  static func run(_ arguments: [String]) throws -> Data {
    let token = try UpdateAccess.read()
    let process = try Self.process(arguments)
    let input = Pipe(), output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    process.standardError = output
    try process.run()
    try input.fileHandleForWriting.write(contentsOf: token)
    try input.fileHandleForWriting.close()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      let detail = String(decoding: bytes.prefix(600), as: UTF8.self)
      throw PlannerError(detail.isEmpty ? "Xcode와 Python 3 설치를 확인하세요." : detail)
    }
    return bytes
  }
}

struct PlannerRelease: Decodable {
  let version: String, build: Int, sha: String, notes: String
}

@MainActor final class SoftwareUpdate: ObservableObject {
  @Published var settingsTab = 0
  @Published private(set) var release: PlannerRelease?
  @Published private(set) var busy = false
  @Published private(set) var message = ""
  @Published private(set) var job: URL?
  @Published private(set) var prepared = false
  @Published var automatic = UserDefaults.standard.bool(forKey: "automaticUpdateChecks") {
    didSet { UserDefaults.standard.set(automatic, forKey: "automaticUpdateChecks") }
  }
  let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
  weak var app: DesktopApp?
  private var timer: Timer?
  var available: Bool {
    guard let release else { return false }
    return release.build > build && release.version.compare(current, options: .numeric) != .orderedAscending
  }

  func simulateReleaseForChecks(_ enabled: Bool) {
    guard Bundle.main.bundleIdentifier?.contains(".verification") == true else { return }
    release = enabled ? PlannerRelease(version: "99.0", build: build + 1,
      sha: String(repeating: "a", count: 40), notes: String(repeating: "긴 업데이트 안내 ", count: 30)) : nil
  }

  func start(_ owner: DesktopApp) {
    app = owner
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--planner-updated"), args.indices.contains(i + 1),
       let id = UUID(uuidString: args[i + 1]), !owner.store.blocked {
      let dir = owner.store.folder.appendingPathComponent("Updates").appendingPathComponent(id.uuidString)
      job = dir
      try? Data(current.utf8).write(to: dir.appendingPathComponent("ready"), options: .atomic)
      message = "버전 " + current + " 설치가 완료됐습니다."
    }
    checkIfDue()
    timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.checkIfDue() }
    }
  }
  private func checkIfDue() {
    let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
    if automatic && !busy && !prepared
        && Date().timeIntervalSince(last) >= 86400 { check() }
  }
  func connect(_ token: String) {
    do {
      try UpdateAccess.save(token)
      automatic = true
      check()
    } catch { message = error.localizedDescription }
  }
  func disconnect() {
    do {
      try UpdateAccess.remove()
      automatic = false
      release = nil
      prepared = false
      app?.refreshFocus(at: Date())
      message = "앱의 토큰을 삭제하고 자동 확인을 껐습니다."
    } catch { message = error.localizedDescription }
  }
  func check() {
    guard !busy, !prepared else { return }
    busy = true
    message = "GitHub에서 최신 버전 확인 중…"
    Task {
      defer { busy = false }
      do {
        let next = try await Task.detached {
          try JSONDecoder().decode(PlannerRelease.self, from: UpdateTool.run(["check"]))
        }.value
        if UserDefaults.standard.object(forKey: "automaticUpdateChecks") == nil { automatic = true }
        release = next
        UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
        message = available ? "새 버전이 있습니다." : "현재 최신 버전을 사용 중입니다."
        app?.refreshFocus(at: Date())
      } catch {
        release = nil
        app?.refreshFocus(at: Date())
        message = error.localizedDescription
      }
    }
  }
  private func readyToQuit() throws -> Store {
    guard let app, let store = app.store, !store.blocked, !app.probe,
      Bundle.main.bundleURL.standardizedFileURL.path == "/Applications/Winter Planner.app" else {
      throw PlannerError("응용 프로그램에 설치된 앱에서 실행하고 데이터 복구 상태를 확인하세요.")
    }
    guard app.nav.sheet == nil, app.window.attachedSheet == nil, app.desktopEditor?.isVisible != true,
          app.settingsWindow?.attachedSheet == nil, !app.reminders.editing, !app.mobile.busy, NSApp.modalWindow == nil else {
      throw PlannerError("편집창을 저장하고 닫은 뒤 동기화가 끝나면 다시 시도하세요.")
    }
    return store
  }
  func cancelPrepared() {
    guard prepared, !busy else { return }
    // Keep both the JSON backup and build log available for recovery.
    prepared = false
    if let staged = job?.appendingPathComponent("Winter Planner.app"),
       FileManager.default.fileExists(atPath: staged.path) {
      do { try FileManager.default.trashItem(at: staged, resultingItemURL: nil) }
      catch { message = "설치를 취소했습니다. 빌드 폴더에 앱과 백업이 남아 있습니다."; return }
    }
    message = "설치를 취소했습니다. 백업과 빌드 기록은 유지됩니다."
  }
  func install() {
    guard let release, available, !busy else { return }
    busy = true
    Task {
      defer { busy = false }
      do {
        let store = try readyToQuit()
        let args = [release.version, String(release.build)]
        if !prepared {
          let dir = store.folder.appendingPathComponent("Updates").appendingPathComponent(UUID().uuidString)
          try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                  attributes: [.posixPermissions: 0o700])
          job = dir
          try store.export(dir.appendingPathComponent("before-build.json"))
          message = "백업 완료 · 소스 다운로드, Xcode 빌드 및 서명 확인 중…"
          _ = try await Task.detached {
            try UpdateTool.run(["prepare", dir.lastPathComponent] + args + [release.sha])
          }.value
          prepared = true
        }
        guard let job else { throw PlannerError("업데이트 폴더를 찾지 못했습니다.") }
        let final = try readyToQuit()
        try final.export(job.appendingPathComponent("before-install.json"))
        let tool = try UpdateTool.process(["install", job.lastPathComponent] + args + [String(getpid())])
        try tool.run()
        NSApp.terminate(nil)
      } catch { message = error.localizedDescription }
    }
  }
}

struct UpdateSettings: View {
  @ObservedObject var updater: SoftwareUpdate
  @LocalState private var token = ""
  @LocalState private var confirm = false
  var body: some View {
    Section("Winter Planner " + updater.current) {
      Toggle("하루 한 번 자동 확인", isOn: $updater.automatic)
      Text("첫 연결 후 자동 확인이 켜집니다. 새 버전은 메뉴 막대에 ↑로 표시되며 설치는 직접 시작합니다.").font(.caption)
      if let release = updater.release, updater.available {
        Text("최신 버전 " + release.version).bold()
        Text(verbatim: release.notes).font(.callout).textSelection(.enabled)
        Link("GitHub에서 변경 내용 확인", destination:
          URL(string: "https://github.com/lunarjg/Play/commit/" + release.sha)!)
      }
      if !updater.message.isEmpty { Text(updater.message).font(.callout).textSelection(.enabled) }
      HStack {
        if updater.busy { ProgressView().controlSize(.small) }
        Button("업데이트 확인") { updater.check() }.disabled(updater.prepared)
        if updater.prepared { Button("설치 취소") { updater.cancelPrepared() } }
        if updater.available {
          Button(updater.prepared ? "설치 계속" : "지금 업데이트") { confirm = true }
            .buttonStyle(.borderedProminent)
        }
      }.disabled(updater.busy)
      if let job = updater.job {
        Button("백업 및 빌드 기록 보기") { NSWorkspace.shared.open(job) }
      }
    }.confirmationDialog("업데이트 후 앱을 재시작할까요?", isPresented: $confirm, titleVisibility: .visible) {
      Button("백업 후 설치") { updater.install() }
      Button("취소", role: .cancel) {}
    } message: {
      Text("lunarjg/Play · winter-planner-standalone\n" + (updater.release?.sha ?? "") +
        "\n이 커밋의 빌드 스크립트를 내 권한으로 실행하고 Xcode로 서명합니다. 변경 내용을 확인하고 작업을 저장해 주세요.")
    }
    Section("비공개 GitHub 연결") {
      Text("GitHub CLI에 로그인했다면 먼저 업데이트 확인을 누르세요. 또는 Play 저장소만 선택하고 Contents 읽기 권한으로 토큰을 만드세요.").font(.caption)
      Link("GitHub에서 읽기 토큰 만들기", destination:
        URL(string: "https://github.com/settings/personal-access-tokens/new?name=WinterPlanner&contents=read")!)
      SecureField("Fine-grained token", text: $token)
      HStack {
        Button("키체인에 저장 후 확인") { updater.connect(token); token = "" }.disabled(token.isEmpty)
        Button("토큰 삭제") { updater.disconnect(); token = "" }
      }.disabled(updater.busy || updater.prepared)
      Button("업데이트 폴더 열기") {
        let path = FileManager.default.homeDirectoryForCurrentUser
          .appendingPathComponent("Library/Application Support/WinterPlanner/Updates")
        try? FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        NSWorkspace.shared.open(path)
      }
    }
  }
}
