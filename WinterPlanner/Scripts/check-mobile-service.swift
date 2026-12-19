import Foundation

@main enum ServiceCheck {
  @MainActor static func main() async throws {
    let fm = FileManager.default
    let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at:temp) }
    try fm.createDirectory(at:temp,withIntermediateDirectories:true)
    let links = MobileSharing()
    let store = Store(folder:temp.appendingPathComponent("local"))
    links.start(store,resume:false)
    let mac = temp.appendingPathComponent(PhoneLink.snapshotName), phone = temp.appendingPathComponent(PhoneLink.queueName)
    let empty = Data(#"{"kind":"empty","format":1}"#.utf8)
    try empty.write(to:mac); try empty.write(to:phone)
    func idle() async throws {
      for _ in 0..<500 where links.busy { try await Task.sleep(nanoseconds:20_000_000) }
      guard !links.busy else { throw PlannerError("Sync timed out.") }
    }
    func check(_ ok: Bool,_ title: String) throws {
      guard ok else { throw PlannerError("FAILED: " + title + " (" + links.status + ")") }
      print("PASS  " + title)
    }
    links.connect(temp); defer { links.disconnect() }
    try await idle()
    let bytes = try Data(contentsOf:mac)
    let header = try JSONSerialization.jsonObject(with:bytes) as? [String:Any]
    try check(header?["kind"] as? String == "mobile-snapshot","Shared folder publishes first Mac snapshot")
    let pair = store.data.phone!.pair
    let op = PhoneOperation(id:UUID(),action:"focus",seconds:1500,time:1800000000)
    let payload = try JSONEncoder().encode(PhoneQueue(pair:pair,operations:[op]))
    try payload.write(to:phone)
    links.refresh(); try await idle()
    try check(store.data.logs.count == 1 && store.data.logs.first?.seconds == 1500,"Shared file becomes a saved focus record")
    links.refresh(force:true); try await idle()
    let latest = try JSONSerialization.jsonObject(with:Data(contentsOf:mac)) as! [String:Any]
    try check((latest["receipts"] as? [String:String])?[op.id.uuidString] == "" && store.data.logs.count == 1,"Mac writes acknowledgment and ignores repeated queue")
    try Data(#"{"kind":"mobile-snapshot","pair":"foreign"}"#.utf8).write(to:mac)
    links.refresh(force:true); try await idle()
    try check(links.status.contains("another planner") && (try String(contentsOf:mac)).contains("foreign"),"Foreign snapshot preserved")
    try Data("{".utf8).write(to:phone)
    links.refresh(force:true); try await idle()
    try check(store.data.logs.count == 1 && !links.status.hasPrefix("Last checked"),"Incomplete cloud update preserves local data")
  }
}
